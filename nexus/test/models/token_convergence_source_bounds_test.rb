require "test_helper"

# The credential sweeps have two separate boundedness obligations: each
# retention cause must enter its own ordered index, and every predicate that
# crosses an authority owner must run only after a bare source window has
# consumed scan budget. These tests use the production relations themselves.
class TokenConvergenceSourceBoundsTest < ActiveJob::TestCase
  include ActiveSupport::Testing::ConstantStubbing

  test "access-token reap splits causes without exceeding or double-spending its budget" do
    now = Time.current
    revoked = insert_access_tokens(1, expires_at: now + 1.day, revoked_at: 31.days.ago).sole
    both = insert_access_tokens(1, expires_at: 31.days.ago, revoked_at: 31.days.ago).sole
    expired = insert_access_tokens(1, expires_at: 31.days.ago, revoked_at: nil).sole

    assert_equal 2, AccessToken.reap(now:, batch_size: 2)
    assert_not AccessToken.exists?(revoked)
    assert_not AccessToken.exists?(both)
    assert AccessToken.exists?(expired),
      "a row matching both causes consumes the shared budget only once"

    assert_equal 1, AccessToken.reap(now:, batch_size: 2)
    assert_not AccessToken.exists?(expired)
    assert_equal 0, AccessToken.reap(now:, batch_size: 2)
  end

  test "access-token reap runs two exact index-aligned production discoveries" do
    now = Time.current
    insert_access_tokens(4_000, expires_at: now + 1.day, revoked_at: nil)
    insert_access_tokens(20, expires_at: now + 1.day, revoked_at: 31.days.ago)
    insert_access_tokens(20, expires_at: 31.days.ago, revoked_at: nil)
    analyze("access_tokens")

    statements = capture_sql do
      AccessToken.transaction(requires_new: true) do
        AccessToken.reap(now:, batch_size: 30)
        raise ActiveRecord::Rollback
      end
    end.select { |sql, _binds| access_token_discovery?(sql) }

    assert_equal 2, statements.length
    assert statements.none? { |sql, _binds| sql.include?(" OR ") }

    revoked_plan = explain_analyze(statement_for(statements, "revoked_at"))
    expired_plan = explain_analyze(statement_for(statements, "expires_at"))
    assert_match(/index_access_tokens_on_revoked_at_and_id/, revoked_plan)
    assert_match(/index_access_tokens_on_expires_at_and_id/, expired_plan)
    assert_no_match(/Seq Scan on access_tokens(?:\s|$)/, revoked_plan)
    assert_no_match(/Seq Scan on access_tokens(?:\s|$)/, expired_plan)
  end

  test "access-token source rows spend budget even when the applying delete loses" do
    now = Time.current
    insert_access_tokens(2, expires_at: now + 1.day, revoked_at: 31.days.ago)
    insert_access_tokens(2, expires_at: 31.days.ago, revoked_at: nil)

    statements = capture_sql do
      stub_id_delete_loss(AccessToken) do
        @access_reap = AccessToken.send(:reap_batch, now:, batch_size: 2)
      end
    end

    assert_equal 0, @access_reap[:reaped]
    assert_equal 2, @access_reap[:scanned]
    assert @access_reap.more?
    discoveries = statements.select { |sql, _binds| access_token_discovery?(sql) }
    assert_equal 1, discoveries.count { |sql, _binds| sql.include?('"revoked_at" <=') }
    assert_equal 0, discoveries.count { |sql, _binds| sql.include?('"expires_at" <=') },
      "a full materialized revoked window leaves no budget for the next cause"
  end

  test "refresh evidence source rows spend budget even when the applying delete loses" do
    now = Time.current
    family = insert_families(1, last_used_at: now, revoked_at: nil).sole
    insert_refresh_tokens(
      2, family_id: family, consumed_at: nil,
      revoked_at: now - RefreshToken::EVIDENCE_RETENTION - 1.day
    )
    insert_refresh_tokens(
      2, family_id: family,
      consumed_at: now - RefreshToken::EVIDENCE_RETENTION - 1.day,
      revoked_at: nil
    )

    statements = capture_sql do
      stub_id_delete_loss(RefreshToken) do
        @refresh_reap = RefreshToken.reap(now:, batch_size: 2)
      end
    end

    assert_equal 0, @refresh_reap[:reaped]
    assert_equal 2, @refresh_reap[:scanned]
    assert @refresh_reap.more?
    discoveries = statements.select { |sql, _binds| refresh_token_evidence_discovery?(sql) }
    assert_equal 1, discoveries.count { |sql, _binds| sql.include?('"revoked_at" <=') }
    assert_equal 0, discoveries.count { |sql, _binds| sql.include?('"consumed_at" <=') },
      "a full materialized revoked window leaves no budget for the next cause"
  end

  test "refresh convergence carries and parks its lapsed-family cursor" do
    now = Time.current
    lapsed_at = now - RefreshTokenFamily::INACTIVITY_WINDOW -
      RefreshToken::POST_LAPSE_RETENTION - 1.day
    lapsed = insert_families(3, last_used_at: lapsed_at, revoked_at: nil)
    live_family = insert_families(1, last_used_at: now, revoked_at: nil).sole
    insert_refresh_tokens(
      2, family_id: live_family, consumed_at: nil,
      revoked_at: now - RefreshToken::EVIDENCE_RETENTION - 1.day
    )
    lapsed.each do |family_id|
      insert_refresh_tokens(1, family_id: family_id, consumed_at: nil, revoked_at: nil)
    end

    first = RefreshToken.converge(now:, batch_size: 4, lapsed_after: nil)
    assert_equal 4, first[:scanned]
    assert_instance_of Array, first.cursor.first
    assert_nil first.cursor.last
    assert first.more?

    second = RefreshToken.converge(
      now:, batch_size: 4,
      lapsed_after: first.cursor.first
    )
    assert_equal false, second.cursor.first,
      "the completed lapsed walk parks instead of restarting at the top"
    assert_nil second.cursor.last
    assert_not second.more?

    third_sql = capture_sql do
      @third = RefreshToken.converge(
        now:, batch_size: 4,
        lapsed_after: second.cursor.first
      )
    end
    assert third_sql.none? { |sql, _binds| lapsed_family_window?(sql) },
      "a parked lapsed walk does not rescan on subsequent continuation calls"
    assert_not @third.more?
  end

  private

    def insert_access_tokens(count, expires_at:, revoked_at:)
      now = Time.current
      prefix = SecureRandom.hex(3)
      rows = Array.new(count) do |index|
        {
          account_id: users(:member).account_id,
          user_id: users(:member).id,
          name: "Bounded source probe",
          source: "personal",
          credential_plane: "member",
          lookup_id: "#{prefix}a#{index.to_s.rjust(16, "0")}",
          secret_digest: "probe",
          expires_at: expires_at,
          revoked_at: revoked_at,
          user_authority_generation: users(:member).authority_generation,
          created_at: now,
          updated_at: now,
        }
      end
      AccessToken.insert_all!(rows, returning: %w[id]).rows.flatten
    end

    def insert_families(count, last_used_at:, revoked_at:)
      now = Time.current
      member = create_agent_member(
        display_name: "Bounded source owner",
        agent_identifier: "bounded-#{SecureRandom.hex(6)}"
      )
      executor = member.executors.create!(
        account: member.account,
        executor_kind: :agent,
        display_name: "Bounded source executor"
      )
      base_epoch = executor.credential_epoch + SecureRandom.random_number(1_000_000) + 1
      rows = Array.new(count) do |index|
        {
          account_id: member.account_id,
          user_id: member.id,
          access_token_name: "Bounded family #{index}",
          executor_id: executor.id,
          credential_epoch: base_epoch + index,
          user_authority_generation: member.authority_generation,
          last_used_at: last_used_at + index,
          revoked_at: revoked_at,
          created_at: now,
          updated_at: now,
        }
      end
      RefreshTokenFamily.insert_all!(rows, returning: %w[id]).rows.flatten
    end

    def insert_refresh_tokens(count, family_id:, consumed_at:, revoked_at:)
      now = Time.current
      family = RefreshTokenFamily.find(family_id)
      prefix = SecureRandom.hex(3)
      rows = Array.new(count) do |index|
        {
          account_id: family.account_id,
          user_id: family.user_id,
          refresh_token_family_id: family.id,
          lookup_id: "#{prefix}r#{index.to_s.rjust(16, "0")}",
          secret_digest: "probe",
          consumed_at: consumed_at,
          revoked_at: revoked_at,
          created_at: now,
          updated_at: now,
        }
      end
      RefreshToken.insert_all!(rows, returning: %w[id]).rows.flatten
    end

    def analyze(table)
      ApplicationRecord.lease_connection.execute("ANALYZE #{table}")
    end

    def capture_sql
      statements = []
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        sql = payload[:sql].to_s
        if sql.match?(/\A(?:SELECT|UPDATE|DELETE)/)
          statements << [sql.dup, payload.fetch(:binds).dup]
        end
      end
      yield
      statements
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
    end

    def stub_id_delete_loss(model, &block)
      original_where = model.method(:where)
      stubbed_where = lambda do |*args, **kwargs|
        relation = original_where.call(*args, **kwargs)
        relation.define_singleton_method(:delete_all) { 0 } if kwargs.key?(:id)
        relation
      end
      model.stub(:where, stubbed_where, &block)
    end

    def access_token_discovery?(sql)
      sql.start_with?('SELECT "access_tokens"."id" FROM "access_tokens"') &&
        (sql.include?('"revoked_at" <=') || sql.include?('"expires_at" <='))
    end

    def refresh_token_evidence_discovery?(sql)
      sql.start_with?('SELECT "refresh_tokens"."id" FROM "refresh_tokens"') &&
        (sql.include?('"revoked_at" <=') || sql.include?('"consumed_at" <='))
    end

    def lapsed_family_window?(sql)
      sql.start_with?('SELECT "refresh_token_families"."last_used_at"') &&
        sql.include?('"refresh_token_families"."id"')
    end

    def statement_for(statements, column)
      statements.find { |sql, _binds| sql.include?(%Q("#{column}" <=)) } ||
        flunk("missing #{column} discovery")
    end

    def explain_analyze(statement)
      sql, binds = statement
      ApplicationRecord.lease_connection.select_values(
        "EXPLAIN (ANALYZE, BUFFERS) #{sql}", "EXPLAIN", binds
      ).join("\n")
    end
end
