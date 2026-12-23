require "test_helper"

class CredentialConvergenceTest < ActiveSupport::TestCase
  setup do
    @member = create_agent_member(
      display_name: "Convergence",
      agent_identifier: "install-convergence"
    )
    @executor = @member.executors.create!(
      account: @member.account,
      executor_kind: :agent,
      display_name: "Convergence app"
    )
  end

  test "synchronous authority transitions stamp credential rows without lazy marker walks" do
    now = Time.current
    family = build_family
    accesses = 3.times.map { build_access(family:, plane: :executor_transport) }
    refreshes = accesses.each_with_index.map do |access, index|
      build_refresh(family:, access:, consumed_at: (now if index < 2))
    end

    assert accesses.all?(&:executor_usable?)
    @executor.revoke_credentials

    assert accesses.none? { |access| access.reload.executor_usable? }
    assert_not_predicate refreshes.last.reload, :current?
    assert_not_predicate family.reload, :rotation_acceptable?
    assert_predicate family, :revoked?
    assert_equal 3, family.access_tokens.where.not(revoked_at: nil).count
    assert_equal 3, family.refresh_tokens.where.not(revoked_at: nil).count

    first_access = family.access_tokens.where.not(revoked_at: nil).order(:id).first
    first_mark = first_access.revoked_at

    idle = AccessToken.converge(now:, batch_size: 10_000)
    assert_equal [0, 0], [idle[:marked], idle[:reaped]]
    assert_equal first_mark, first_access.reload.revoked_at,
      "later convergence passes never overwrite synchronous revocation stamps"
  end

  test "access convergence reaps aged tokens in bounded batches with zero marker work" do
    now = Time.current
    stale_family = build_family
    stale = 3.times.map do
      build_access(
        family: stale_family,
        expires_at: now - AccessToken::REAP_RETENTION - 1.minute
      )
    end

    first = AccessToken.converge(now:, batch_size: 2)
    assert_equal [0, 2, 2, true], [first[:marked], first[:reaped], first[:scanned], first.more?]
    assert_nil first.cursor

    second = AccessToken.converge(now:, batch_size: 2)
    assert_equal [0, 1, 1, false], [second[:marked], second[:reaped], second[:scanned], second.more?]
    assert stale.none? { |access| AccessToken.exists?(access.id) }
    idle = AccessToken.converge(now:, batch_size: 10_000)
    assert_equal 0, idle[:marked] + idle[:reaped]
  end

  test "refresh convergence reaps aged evidence in bounded batches with zero marker work" do
    now = Time.current
    stale_family = build_family
    stale_access = build_access(family: stale_family)
    stale = 3.times.map do
      build_refresh(
        family: stale_family,
        access: stale_access,
        consumed_at: now - RefreshToken::EVIDENCE_RETENTION - 1.minute
      )
    end

    first = RefreshToken.converge(now:, batch_size: 2)
    assert_equal [0, 2, 2, true], [first[:marked], first[:reaped], first[:scanned], first.more?]

    second = RefreshToken.converge(now:, batch_size: 2, lapsed_after: first.cursor.first)
    assert_equal [0, 1], [second[:marked], second[:reaped]]
    assert stale.none? { |refresh| RefreshToken.exists?(refresh.id) }
    idle = RefreshToken.converge(now:, batch_size: 10_000)
    assert_equal 0, idle[:marked] + idle[:reaped]
  end

  test "family convergence reaps lapsed tombstones in bounded batches with zero marker work" do
    now = Time.current
    stale = 3.times.map do |index|
      member = create_agent_member(
        display_name: "Stale family #{index}",
        agent_identifier: "stale-family-#{index}"
      )
      build_family(
        user: member,
        executor: address_for(member),
        last_used_at: reapable_lapse(now) - 1.minute
      )
    end

    first = RefreshTokenFamily.converge(now:, batch_size: 2)
    assert_equal [0, 2, 2, true], [first[:marked], first[:reaped], first[:scanned], first.more?]

    second = RefreshTokenFamily.converge(now:, batch_size: 2, reap_after: first.cursor.last)
    assert_equal [0, 1, 1, false], [second[:marked], second[:reaped], second[:scanned], second.more?]
    assert stale.none? { |family| RefreshTokenFamily.exists?(family.id) }
    idle = RefreshTokenFamily.converge(now:, batch_size: 10_000)
    assert_equal 0, idle[:marked] + idle[:reaped]
  end

  test "synchronous revocation ignores reversible steward inactivity on agent lineages" do
    member = create_agent_member(
      steward: users(:member),
      display_name: "Stewarded",
      agent_identifier: "install-stewarded"
    )
    family = build_family(user: member, executor: address_for(member))
    access = build_access(family:)
    refresh = build_refresh(family:, access:)

    users(:member).suspend
    assert_not access.reload.usable?
    # The lineage stays rotatable: every lineage is executor-bound now, and a bound lineage's
    # authority is its address, which a steward's suspension does not touch. Member authority is
    # re-checked where it belongs — in RefreshTokens::Rotate, not in this predicate.
    assert_predicate refresh.reload, :current?
    assert_predicate family, :rotation_acceptable?
    assert_nil family.reload.revoked_at
    assert_nil access.reload.revoked_at

    users(:member).reload.reactivate
    assert access.reload.usable?
    assert_predicate refresh.reload, :current?
    assert_predicate family.reload, :rotation_acceptable?

    # Profile removal preserves the address, advances its epoch, and revokes its lineages synchronously.
    families = 3.times.map do |index|
      owner = create_agent_member(
        display_name: "Ended #{index}",
        agent_identifier: "install-ended-#{index}"
      )
      build_family(user: owner, executor: address_for(owner))
    end
    families.each { |candidate| candidate.user.remove }

    assert families.none? { |candidate| candidate.reload.rotation_acceptable? }
    assert families.all? { |candidate| candidate.reload.revoked? }
    idle = RefreshTokenFamily.converge(batch_size: 10_000)
    assert_equal 0, idle[:marked] + idle[:reaped]
  end

  test "executor credential revocation synchronously fences and stamps device credentials" do
    credential = create_bound_credential(executor: @executor)
    assert credential.token.executor_usable?

    @executor.revoke_credentials

    assert_not credential.token.reload.executor_usable?
    assert credential.token.revoked?
    assert credential.token.refresh_token_family.reload.revoked?
  end

  test "Agent removal synchronously revokes executor-bound transport credentials" do
    credential = create_bound_credential(executor: @executor)
    family = credential.token.refresh_token_family

    @member.remove

    assert_nil AccessToken.authenticate_token(credential.secret)
    assert_nil AccessToken.authenticate_executor_token(credential.secret)
    assert_not family.reload.rotation_acceptable?
    assert_not_nil family.revoked_at
    assert_not_nil credential.token.reload.revoked_at
  end

  test "consumed refresh evidence follows its own retention clock in bounded batches" do
    now = Time.current
    family = build_family(last_used_at: now)
    access = build_access(family:)
    stale = 3.times.map do
      build_refresh(
        family:,
        access:,
        consumed_at: now - RefreshToken::EVIDENCE_RETENTION - 1.minute
      )
    end
    recent = build_refresh(
      family:,
      access:,
      consumed_at: now - RefreshToken::EVIDENCE_RETENTION + 1.minute
    )
    current = build_refresh(family:, access:)

    assert_equal 2, RefreshToken.reap(now:, batch_size: 2)[:reaped]
    assert_equal 1, stale.count { |refresh| RefreshToken.exists?(refresh.id) }
    assert_equal 1, RefreshToken.reap(now:, batch_size: 2)[:reaped]
    assert_equal 0, RefreshToken.reap(now:, batch_size: 2)[:reaped]

    assert stale.none? { |refresh| RefreshToken.exists?(refresh.id) }
    assert RefreshToken.exists?(recent.id)
    assert RefreshToken.exists?(current.id)
    assert RefreshTokenFamily.exists?(family.id),
      "a continually rotating family must not retain all of its consumed evidence"
  end

  test "revoked refresh evidence follows its own retention clock" do
    now = Time.current
    family = build_family(last_used_at: now)
    access = build_access(family:)
    stale = build_refresh(
      family:,
      access:,
      revoked_at: now - RefreshToken::EVIDENCE_RETENTION - 1.minute
    )
    recent = build_refresh(
      family:,
      access:,
      revoked_at: now - RefreshToken::EVIDENCE_RETENTION + 1.minute
    )

    assert_equal 1, RefreshToken.reap(now:, batch_size: 2)[:reaped]
    assert_not RefreshToken.exists?(stale.id)
    assert RefreshToken.exists?(recent.id)
    assert RefreshTokenFamily.exists?(family.id)
  end

  test "current refresh tokens and the family tombstone retain the lapse ladder" do
    now = Time.current
    family = build_family(last_used_at: reapable_lapse(now) - 1.minute)
    access = build_access(
      family:,
      expires_at: now - AccessToken::REAP_RETENTION - 1.minute
    )
    current = build_refresh(family:, access:)
    # A later connection on the same durable address advances its epoch
    # before creating the next lineage.
    advance_credential_epoch(@executor)
    retained_family = build_family(last_used_at: reapable_lapse(now) + 1.minute)
    retained_access = build_access(
      family: retained_family,
      expires_at: now - AccessToken::REAP_RETENTION + 1.minute
    )
    retained_refresh = build_refresh(family: retained_family, access: retained_access)

    assert_equal 1, RefreshToken.reap(now:, batch_size: 2)[:reaped]
    assert_not RefreshToken.exists?(current.id)
    assert RefreshToken.exists?(retained_refresh.id)
    assert_equal 0, RefreshTokenFamily.reap(now:, batch_size: 2)

    assert_equal 0, RefreshToken.reap(now:, batch_size: 2)[:reaped]
    assert_equal 0, RefreshTokenFamily.reap(now:, batch_size: 2),
      "the retained access-token audit row keeps the family tombstone"

    assert_equal 1, AccessToken.reap(now:, batch_size: 2)
    assert AccessToken.exists?(retained_access.id)
    assert_equal 1, RefreshTokenFamily.reap(now:, batch_size: 2)
    assert_not RefreshTokenFamily.exists?(family.id)
    assert RefreshTokenFamily.exists?(retained_family.id)
  end

  test "access-token reaping advances one bounded batch per invocation" do
    now = Time.current
    family = build_family
    accesses = 3.times.map do
      build_access(
        family:,
        expires_at: now - AccessToken::REAP_RETENTION - 1.minute
      )
    end

    assert_equal 2, AccessToken.reap(now:, batch_size: 2)
    assert_equal 1, accesses.count { |access| AccessToken.exists?(access.id) }
    assert_equal 1, AccessToken.reap(now:, batch_size: 2)
    assert_equal 0, AccessToken.reap(now:, batch_size: 2)
    assert accesses.none? { |access| AccessToken.exists?(access.id) }
  end

  test "family reaping advances one bounded batch per invocation" do
    now = Time.current
    families = 3.times.map do |index|
      member = create_agent_member(
        display_name: "Reapable family #{index}",
        agent_identifier: "reapable-family-#{index}"
      )
      build_family(
        user: member,
        executor: address_for(member),
        last_used_at: reapable_lapse(now) - 1.minute
      )
    end

    assert_equal 2, RefreshTokenFamily.reap(now:, batch_size: 2)
    assert_equal 1, families.count { |family| RefreshTokenFamily.exists?(family.id) }
    assert_equal 1, RefreshTokenFamily.reap(now:, batch_size: 2)
    assert_equal 0, RefreshTokenFamily.reap(now:, batch_size: 2)
    assert families.none? { |family| RefreshTokenFamily.exists?(family.id) }
  end

  test "executor convergence ignores Agent lifecycle and reaps one bounded batch per invocation" do
    member = create_agent_member(
      display_name: "Executor cleanup",
      agent_identifier: "install-executor-cleanup"
    )
    # Distinct runner identities belong to a human, so a batch of them also
    # proves convergence ignores the Agent lifecycle entirely.
    executors = 3.times.map do |index|
      member.account.executors.create!(
        executor_kind: :runner,
        display_name: "Runner #{index}",
        registration_identifier: "cleanup-install-#{index}",
        manager: users(:owner),
        assignment_scope: :user_private
      )
    end
    member.remove

    assert_equal 0, Executor.converge(batch_size: 10_000)[:converged]
    assert executors.all? { |executor| executor.reload.active? }
    assert executors.all? { |executor| executor.transport_authorized_at?(1) }

    executors.each(&:revoke)
    # Reap owns the slots the shutdown window leaves: with batch 2 that is
    # one deletion per bounded invocation, so the backlog drains one row per
    # call and each call stays within its budget.
    reaped = []
    10.times do
      result = Executor.converge(batch_size: 2)
      assert_operator result[:scanned], :<=, 2
      reaped << result[:reaped]
      break if Executor.where(id: executors.map(&:id)).none?
    end
    assert_equal [1, 1, 1], reaped
    assert_equal 0, Executor.where(id: executors.map(&:id)).count
    assert_equal 0, Executor.converge(batch_size: 10_000)[:converged]

    free = @member.account.executors.create!(
      executor_kind: :runner,
      display_name: "Free runner",
      registration_identifier: "free-install",
      manager: users(:owner),
      assignment_scope: :user_private
    )
    # The retained case must carry a credential, so it uses the Agent
    # Profile's own delivery address; a runner's transport credential has no
    # owning member and arrives with the runner connection.
    retained_agent = create_agent_member(
      display_name: "Retained agent",
      agent_identifier: "install-retained-agent"
    )
    blocked = retained_agent.executors.create!(
      account: retained_agent.account,
      executor_kind: :agent,
      display_name: "Retained app"
    )
    retained_family = build_family(
      user: retained_agent,
      executor: blocked,
      last_used_at: reapable_lapse(Time.current) - 1.minute
    )
    free.revoke
    blocked.revoke

    assert_equal 1, Executor.reap(batch_size: 10)
    assert_not Executor.exists?(free.id)
    assert Executor.exists?(blocked.id), "one retained dependency does not block another candidate"

    assert_equal 1, RefreshTokenFamily.reap(batch_size: 10)
    assert_not RefreshTokenFamily.exists?(retained_family.id)
    assert_equal 1, Executor.reap(batch_size: 10)
    assert_not Executor.exists?(blocked.id)
  end

  test "executor reap retains a Runner while a Human application family binds it" do
    human = users(:owner)
    runner = human.account.executors.create!(
      executor_kind: :runner,
      display_name: "Application runner",
      registration_identifier: "application-retained-runner",
      manager: human,
      assignment_scope: :user_private
    )
    family = human.refresh_token_families.create!(
      account: human.account,
      client_id: OAuth::APPLICATION_CLIENT_ID,
      access_token_name: "Application login",
      bound_runner: runner,
      user_authority_generation: human.authority_generation,
      identity_recovery_generation: human.identity.credential_recovery_generation,
      last_used_at: reapable_lapse(Time.current) - 1.minute
    )
    runner.revoke

    assert_equal 0, Executor.where(id: runner.id).reap
    assert Executor.exists?(runner.id)
    assert_equal 1, RefreshTokenFamily.where(id: family.id).reap
    assert_equal 1, Executor.where(id: runner.id).reap
    assert_not Executor.exists?(runner.id)
  end

  test "credential reapers release terminal device audit references independently" do
    now = Time.current
    family = build_family(last_used_at: reapable_lapse(now) - 1.minute)
    access = build_access(
      family:,
      expires_at: now - AccessToken::REAP_RETENTION - 1.minute
    )
    refresh = build_refresh(family:, access:)
    authorization = DeviceAuthorizations::Issue.call(
      account: @member.account,
      agent_identifier: "install-audit-reference",
      agent_display_name: "Audit reference",
      requested_executor_display_name: "Audit executor",
    ).authorization
    authorization.update_columns(
      status: "consumed",
      user_id: @member.id,
      executor_id: @executor.id,
      user_authority_generation: @member.authority_generation,
      access_token_id: access.id,
      refresh_token_id: refresh.id,
      updated_at: now - DeviceAuthorization::TERMINAL_RETENTION - 1.minute
    )
    @executor.revoke

    assert_equal 0, RefreshTokenFamily.reap(now:, batch_size: 2)
    assert_equal 1, RefreshToken.reap(now:, batch_size: 2)[:reaped]
    assert_nil authorization.reload.refresh_token_id
    assert_equal access.id, authorization.access_token_id

    assert_equal 1, AccessToken.reap(now:, batch_size: 2)
    assert_nil authorization.reload.access_token_id
    assert_equal 1, RefreshTokenFamily.reap(now:, batch_size: 2)

    assert_equal 0, Executor.reap(batch_size: 2),
      "the retained executor selection remains a durable dependency"
    device_reap = DeviceAuthorization.reap(now:, batch_size: 2)
    assert_equal 1, device_reap[:deleted]
    assert_equal 1, device_reap[:scanned]
    assert_equal 1, Executor.reap(batch_size: 2)
    assert_not Executor.exists?(@executor.id)
  end

  test "cleanup cannot translate Agent removal into executor revocation" do
    member = create_agent_member(
      display_name: "Re-established",
      agent_identifier: "install-re-established"
    )
    executor = member.executors.create!(
      account: member.account,
      executor_kind: :agent,
      display_name: "Re-established app"
    )
    member.remove

    assert_equal 0, Executor.converge(batch_size: 10_000)[:converged]
    assert_predicate executor.reload, :active?
    assert_not executor.transport_authorized_at?(1)
  end

  # An Agent is single-instance, so its address is durable the way a runner's machine is: a person
  # who stops using rho for a month and comes back re-pairs the address they had, instead of being
  # handed a new identity because a credential expired while they were away. Convergence
  # deliberately has no rule that ends an address on lapse — only an explicit revoke does.
  test "an address outlives a lapsed lineage, exactly as a runner's machine does" do
    build_family(last_used_at: (RefreshTokenFamily::INACTIVITY_WINDOW + 1.minute).ago)
    runner = @member.account.executors.create!(
      executor_kind: :runner,
      display_name: "Lapsed runner",
      registration_identifier: "lapsed-install",
      manager: users(:owner),
      assignment_scope: :user_private
    )
    RefreshTokenFamily.create!(
      account: @member.account,
      access_token_name: "Lapsed runner lineage",
      executor: runner,
      credential_epoch: runner.credential_epoch,
      last_used_at: (RefreshTokenFamily::INACTIVITY_WINDOW + 1.minute).ago
    )

    assert_equal 0, Executor.converge(batch_size: 10_000)[:converged]
    assert_predicate @executor.reload, :active?
    assert_predicate runner.reload, :active?
  end

  test "the recurring schedule covers convergence owners through the hygiene job" do
    production = recurring_schedule

    assert_equal "Sweeps::HygieneJob", production.dig("kernel_hygiene_reap", "class")
  end

  private

    # A family is reapable once it lapsed for inactivity AND its replay evidence
    # is no longer needed — the retention ladder now hangs off the lapse,
    # because nothing expires a lineage on a calendar any more.
    def reapable_lapse(now)
      now - RefreshTokenFamily::INACTIVITY_WINDOW - RefreshToken::POST_LAPSE_RETENTION
    end

    # Every lineage is executor-bound. These tests are about MEMBER authority, which still governs
    # the bundle's member credential — that token stays unbound even though its lineage never is.
    def address_for(member)
      member.executors.create!(
        account: member.account, executor_kind: :agent, display_name: "Address"
      )
    end

    def build_family(user: @member, executor: @executor, last_used_at: Time.current)
      RefreshTokenFamily.create!(
        account: user.account,
        user: user,
        access_token_name: "Device connection",
        executor: executor,
        credential_epoch: executor&.credential_epoch,
        user_authority_generation: user.authority_generation,
        last_used_at: last_used_at
      )
    end

    # A connection's bundle carries both halves under one lineage, and they read different
    # authorities: the member credential is unbound and governed by member/steward standing, the
    # transport credential is bound and governed by the address. Every family is executor-bound now,
    # so the plane can no longer be inferred from the family — naming it is what keeps these tests
    # pointed at the authority they mean.
    def build_access(family:, plane: :member, expires_at: AccessToken::OAUTH_TTL.from_now)
      parts = AccessToken::DIGESTED.mint_parts
      bound = plane == :executor_transport
      family.user.access_tokens.create!(
        credential_plane: plane,
        refresh_token_family: family,
        name: family.access_token_name,
        source: :oauth_device,
        lookup_id: parts.lookup_id,
        secret_digest: parts.digest,
        expires_at: expires_at,
        executor: (family.executor if bound),
        credential_epoch: (family.credential_epoch if bound),
        user_authority_generation: family.user_authority_generation
      )
    end

    def build_refresh(family:, access:, consumed_at: nil, revoked_at: nil)
      parts = RefreshToken::DIGESTED.mint_parts
      family.refresh_tokens.create!(
        account: family.account,
        user: family.user,
        access_token: access,
        lookup_id: parts.lookup_id,
        secret_digest: parts.digest,
        consumed_at: consumed_at,
        revoked_at: revoked_at
      )
    end
end
