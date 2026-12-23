require "test_helper"
require_relative "../../test_helpers/row_lock_test_helper"

class ContentBodies::ReplaceTest < ActiveSupport::TestCase
  include RowLockTestHelper

  uses_transaction :test_two_first_writes_for_one_owner_and_role_serialize_on_the_owner

  setup do
    @account = accounts(:cybros)
  end

  def replace(owner: inference_request, role: "input", entries: [], uploads: [], seal: false, readable_text: nil)
    ContentBodies::Replace.call(
      owner: owner, role: role, entries: entries, uploads: uploads, seal: seal, readable_text: readable_text
    )
  end

  test "a body stores ordered entries inline on the row" do
    prefix = [{ "role" => "user", "text" => "one" }, { "role" => "assistant", "text" => "two" }]

    first = replace(entries: prefix)
    assert_predicate first, :accepted?
    assert_equal prefix, first.body.entry_payloads
  end

  test "create-and-seal commits in a single ContentBody INSERT with zero extra queries" do
    owner = create_inference_request
    owner.lock!
    entries = Array.new(64) { |index| { "role" => "user", "text" => "entry #{index}" } }
    statements = []
    subscriber = lambda do |_name, _started, _finished, _unique_id, payload|
      unless payload[:cached] || payload[:name] == "SCHEMA"
        statements << payload[:sql].to_s
      end
    end
    connection = ApplicationRecord.lease_connection
    connection.clear_query_cache
    connection.materialize_transactions

    result = ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") do
      replace(owner: owner, entries: entries, seal: true)
    end

    assert_predicate result, :accepted?
    assert_equal 1, statements.grep(/\AINSERT INTO "content_bodies"/).length
    assert_empty statements.grep(/\AUPDATE "content_bodies"/)
    assert_empty statements.grep(/\ADELETE FROM/)
  end

  def test_two_first_writes_for_one_owner_and_role_serialize_on_the_owner
    owner = create_inference_request
    @first_write_owner_id = owner.id
    payloads = [
      { "text" => "first-#{SecureRandom.hex(4)}" },
      { "text" => "second-#{SecureRandom.hex(4)}" },
    ]

    held = hold_row_lock(InferenceRequest, owner.id)
    calls = payloads.map do |payload|
      start_database_call do
        ContentBodies::Replace.call(
          owner: InferenceRequest.find(owner.id), role: "input",
          entries: [payload], uploads: [], seal: false
        )
      end
    end

    wait_until_waiting_on_lock(*calls.map(&:pid))
    release_row_lock(held)
    held = nil
    results = calls.map { |call| finish_database_call(call) }
    calls = []

    assert results.all?(&:accepted?), "both serialized writes must commit"
    bodies = ContentBody.where(inference_request_id: owner.id, role: "input")
    assert_equal 1, bodies.count, "the owner-role pair remains a singleton"
    assert_equal [bodies.sole.id], results.map { |result| result.body.id }.uniq
    assert_includes payloads, bodies.sole.entry_payloads.sole
  ensure
    begin
      release_row_lock(held) if held
    ensure
      Array(calls).each { |call| stop_database_call(call) }
      ContentBody.where(inference_request_id: @first_write_owner_id).delete_all
      InferenceRequest.where(id: @first_write_owner_id).delete_all
    end
  end

  test "replacement swaps the whole entry set atomically and keeps position order" do
    body = replace(entries: [{ "text" => "a" }, { "text" => "b" }]).body

    result = replace(entries: [{ "text" => "c" }])

    assert_predicate result, :accepted?
    assert_equal body.id, result.body.id
    assert_equal [{ "text" => "c" }], result.body.reload.entry_payloads
  end

  test "sealing is write-once and closes the body to further replacement" do
    sealed = replace(entries: [{ "text" => "a" }], seal: true)
    assert_predicate sealed, :accepted?
    assert_predicate sealed.body, :sealed?

    refused = replace(entries: [{ "text" => "b" }])
    assert_not_predicate refused, :accepted?
    assert_equal :body_sealed, refused.refusal

    first_seal = sealed.body.sealed_at
    sealed.body.update(sealed_at: 1.day.from_now)
    assert_equal first_seal, sealed.body.reload.sealed_at
  end

  test "a sealed body's projected text and entries cannot be rewritten" do
    result = replace(entries: [{ "text" => "original" }], seal: true)
    assert_predicate result, :accepted?

    body = result.body
    assert_not body.update(readable_text: "rewritten")
    assert_equal "original", body.reload.readable_text
    assert_not body.update(entries: [{ "text" => "tampered" }])
  end

  test "the formed aggregate is bounded by count and by bytes" do
    too_many = Array.new(Nexus::SizeBounds.fetch(:body_entry_count_bound) + 1) { { "text" => "x" } }
    refused = replace(entries: too_many)
    assert_not_predicate refused, :accepted?
    assert_equal Nexus::SizeBounds::COUNT_REJECTION, refused.refusal

    oversize = [{ "text" => "x" * (Nexus::SizeBounds.fetch(:snapshot_bound) + 1) }]
    assert_equal Nexus::SizeBounds::REJECTION, replace(entries: oversize).refusal

    agg_bound = Nexus::SizeBounds.fetch(:composed_body_bound)
    entry_overhead = Nexus::SizeBounds.json_bytesize("text" => "")
    piece_len = 800_000 - entry_overhead
    piece = "x" * piece_len
    exact_count = agg_bound / 800_000
    remainder = agg_bound - (exact_count * 800_000) - entry_overhead
    boundary_entries = Array.new(exact_count) { { "text" => piece } } + [{ "text" => "x" * remainder }]
    boundary = replace(owner: create_inference_request, entries: boundary_entries)

    assert_predicate boundary, :accepted?

    refused_owner = create_inference_request
    too_large = replace(
      owner: refused_owner,
      entries: boundary_entries[0...-1] + [{ "text" => "x" * (remainder + 1) }]
    )
    assert_equal Nexus::SizeBounds::REJECTION, too_large.refusal
    assert_not ContentBody.exists?(inference_request: refused_owner)
  end

  test "the formed aggregate is bounded by upload count and by referenced bytes" do
    small = upload
    too_many = Array.new(Nexus::SizeBounds.fetch(:body_upload_count_bound) + 1, small)

    assert_equal Nexus::SizeBounds::COUNT_REJECTION,
      replace(entries: [{ "text" => "a" }], uploads: too_many).refusal

    largest = upload
    bindings = (Nexus::SizeBounds.fetch(:body_upload_bytes_bound) /
      Nexus::SizeBounds.fetch(:upload_bound)) + 1

    largest.stub(:byte_size, Nexus::SizeBounds.fetch(:upload_bound)) do
      assert_equal Nexus::SizeBounds::REJECTION,
        replace(
          owner: create_inference_request, entries: [{ "text" => "a" }],
          uploads: Array.new(bindings, largest)
        ).refusal
    end
  end

  test "readable text is projected from text payloads and null when there are none" do
    spoken = replace(entries: [{ "text" => "one" }, { "text" => "two" }])
    assert_equal "one\ntwo", spoken.body.readable_text

    structured = replace(
      owner: create_inference_request,
      entries: [{ "role" => "user", "parts" => [{ "type" => "text", "text" => "deep" }] }]
    )
    payload = structured.body.entry_payloads.sole
    fallback = Nexus::CanonicalJson.encode(payload)
    assert_nil structured.body.readable_text
    assert_equal fallback, structured.body.effective_text
  end

  test "a body's byte size is stored at the write and equals its effective text under both projections" do
    spoken = replace(entries: [{ "text" => "one" }, { "text" => "two" }])
    assert_equal "one\ntwo".bytesize, spoken.body.byte_size
    assert_equal spoken.body.effective_text.bytesize, spoken.body.byte_size

    structured = replace(
      owner: create_inference_request, seal: true,
      entries: [
        { "role" => "user", "parts" => [{ "type" => "text", "text" => "日本語" }] },
        { "role" => "assistant", "parts" => [{ "type" => "text", "text" => "deep" }] },
      ]
    )
    assert_nil structured.body.readable_text
    assert_equal structured.body.effective_text.bytesize, structured.body.byte_size
    assert_operator structured.body.byte_size, :>, "日本語deep".bytesize

    replaced = replace(entries: [{ "text" => "one, then more" }])
    assert_equal "one, then more".bytesize, replaced.body.reload.byte_size
  end

  test "a sealed body's byte size is as immutable as its text" do
    sealed = replace(entries: [{ "text" => "fixed" }], seal: true).body
    assert_predicate sealed, :sealed?

    sealed.byte_size = 1
    assert_not sealed.valid?
    assert_includes sealed.errors.details.fetch(:byte_size).map { |detail| detail[:error] }, :readonly
  end

  test "effective text executes zero additional SQL queries on loaded bodies" do
    payloads = [
      { "role" => "user", "parts" => [{ "type" => "text", "text" => "one" }] },
      { "role" => "assistant", "parts" => [{ "type" => "text", "text" => "two" }] },
    ]
    body_ids = payloads.map do |payload|
      replace(owner: create_inference_request, entries: [payload]).body.id
    end
    bodies = ContentBody.where(id: body_ids).order(:id).to_a

    assert_no_queries do
      assert_equal payloads.map { |payload| Nexus::CanonicalJson.encode(payload) },
        bodies.map(&:effective_text)
    end
  end

  test "upload replacement stores one liveness join per unique upload" do
    bound_upload = upload
    result = replace(
      entries: [{ "text" => "a" }],
      uploads: [bound_upload, bound_upload]
    )

    assert_predicate result, :accepted?
    assert_equal [bound_upload.id],
      result.body.content_body_uploads.pluck(:content_upload_id)
    assert_equal [result.body.id], bound_upload.content_bodies.pluck(:id)

    released = replace(entries: [{ "text" => "c" }], uploads: [])
    assert_predicate released, :accepted?
    assert_empty released.body.content_body_uploads
  end

  test "readable_text is the writer's when given and projects otherwise" do
    picture = upload
    entry = { "role" => "user", "parts" => [
      { "type" => "text", "text" => "look" },
      { "type" => "upload", "upload_public_id" => picture.public_id },
    ] }

    said = replace(entries: [entry], uploads: [picture], readable_text: "look")
    assert_equal "look", said.body.readable_text
    assert_equal "look".bytesize, said.body.byte_size
    assert_equal "look", said.body.effective_text

    silent = replace(owner: create_inference_request, entries: [entry], uploads: [picture], readable_text: "")
    assert_equal "", silent.body.readable_text
    assert_equal 0, silent.body.byte_size
    assert_equal "", silent.body.effective_text

    projected = replace(owner: create_inference_request, entries: [entry], uploads: [picture])
    assert_nil projected.body.readable_text
    assert_equal Nexus::CanonicalJson.encode(entry), projected.body.effective_text
  end

  test "the upload-bytes bound is not checked on the request role or a composed seed" do
    largest = upload
    bindings = (Nexus::SizeBounds.fetch(:body_upload_bytes_bound) /
      Nexus::SizeBounds.fetch(:upload_bound)) + 1
    invocation = ModelInvocation.create!(
      inference_request: create_inference_request, provider_id: "dev", model_ref: "mock-text",
      request_options: {}, admission_deadline_seconds: 60
    )

    largest.stub(:byte_size, Nexus::SizeBounds.fetch(:upload_bound)) do
      assert_equal Nexus::SizeBounds::REJECTION,
        replace(owner: create_inference_request, entries: [{ "text" => "a" }], uploads: Array.new(bindings, largest)).refusal
      sealed = replace(owner: invocation, role: "request", entries: [{ "text" => "a" }],
        uploads: Array.new(bindings, largest), seal: true)
      assert_predicate sealed, :accepted?
      composed = ContentBodies::Replace.call(owner: create_inference_request, role: "input", entries: [{ "text" => "a" }],
        uploads: Array.new(bindings, largest), composed: true, seal: true)
      assert_predicate composed, :accepted?
    end
  end

  private

    def inference_request
      @inference_request ||= create_inference_request
    end

    def create_inference_request
      InferenceRequest.create!(
        account: @account, workspace: workspaces(:shared), creating_user: users(:member),
        workload: "text_generation"
      )
    end

    def upload
      bytes = "bytes-#{SecureRandom.hex(4)}"
      @account.content_uploads.create!(
        creating_user: users(:member),
        file: ActiveStorage::Blob.create_and_upload!(
          io: StringIO.new(bytes), filename: "a.txt", content_type: "text/plain"
        )
      )
    end
end
