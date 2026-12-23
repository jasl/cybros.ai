require "test_helper"

# Content bodies and uploads are ordinary rows with explicit owner branches and
# write-once sealing over inline JSONB entries.
class ContentSubstrateTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @account = accounts(:cybros)
  end

  # The base table is owner-neutral and every activated branch is named here, so a third one cannot
  # join silently. An ownerless row is not a state to converge — it is invalid.
  #
  # `inference_request` is M3's product branch. `model_invocation` is checkpoint 2's:
  # its `request` role is sealed by the request-snapshot writer, `response`
  # and `reasoning` by terminal apply — a role with no writer is exactly
  # what this test exists to catch (`diagnostic_input` left with the
  # provider-test run, 2026-09-18).
  test "a body without an activated owner branch is invalid" do
    assert_not ContentBody.new(account: @account, role: "input").valid?
    assert_equal %i[inference_request model_invocation input variant
                    task task_operation],
      ContentBody::OWNER_ROLES.keys,
      "each later owner adds its branch beside its own writer — the two " \
      "conversation owners joined with the Conversation round (2026-08-28), " \
      "the loop node with the Dynamic-DAG round's S1 (its prompt writer); a " \
      "standalone loop's steer is a hosted input"
    assert_equal %w[reasoning reasoning_trace request response tool_calls],
      ContentBody::OWNER_ROLES.fetch(:model_invocation).sort,
      "the invocation owns its assembled request, provider results, " \
      "the replay-provenance sidecar (cross-model reasoning stage 1, " \
      "2026-08-29), and the normalized calls a round made (S5a)"
    assert_equal %w[input], ContentBody::OWNER_ROLES.fetch(:inference_request),
      "the inference_request result/reasoning pair never got a writer and its design " \
      "settled on the invocation branch (re-audit trim)"
  end

  test "an invocation-owned body requires its invocation" do
    body = ContentBody.new(
      account: @account, role: "response"
    )

    assert_not body.valid?
    assert_includes body.errors.attribute_names, :base
  end

  # The other half of "exactly one activated shape", which only became
  # reachable when a second branch existed: under checkpoint 1 there was no
  # other owner column to fill in, so the discriminator could not disagree
  # with the row.
  test "a body carrying the owner its discriminator does not name is invalid" do
    inference_request = create_inference_request
    invocation = DevModelLane.create_invocation!(inference_request: inference_request)
    body = ContentBody.new(
      account: @account, role: "input",
      inference_request: inference_request, model_invocation: invocation
    )

    assert_not body.valid?
    assert_includes body.errors.attribute_names, :base
  end

  # A seal carries no digest. One lived here for the compiled request body admission sealed, and a
  # digest earns its place only where it gates a decision — the course correction deleted both.
  test "a seal is a timestamp and carries no digest" do
    body = build_inference_request_body
    body.save!
    body.seal

    assert_predicate body.reload, :sealed?
    assert_not_includes ContentBody.column_names, "sealed_digest"
  end

  # A sealed request records the exact bytes sent to a provider. Appending or rewriting entries
  # afterward would make that record describe bytes never sent, so sealing freezes `entries`.
  test "a sealed body refuses a new entry, not only a changed one" do
    body = build_inference_request_body
    body.entries = [{ "text" => "one" }]
    body.save!
    body.seal

    assert_not body.reload.update(entries: [{ "text" => "one" }, { "text" => "two" }])
    assert body.errors.of_kind?(:entries, :readonly)
    assert_equal [{ "text" => "one" }], body.reload.entry_payloads
  end

  test "a body does not carry unused display or locking mirrors" do
    assert_not_includes ContentBody.column_names, "readable_text_override"
    assert_not_includes ContentBody.column_names, "lock_version"
    assert_not_includes ContentBody.column_names, "owner_kind"
  end

  test "an upload delegates file facts to the normal Active Storage proxy" do
    upload = build_upload
    upload.save!

    assert_instance_of ActiveStorage::Attached::One, upload.file
    assert_equal "clip.wav", upload.filename.to_s
    assert_equal "audio-bytes".bytesize, upload.byte_size
    assert_equal "audio/wav", upload.content_type
  end

  private

    def create_inference_request
      InferenceRequest.create!(
        account: @account, workspace: workspaces(:shared), creating_user: users(:member),
        workload: "text_generation"
      )
    end

    def build_inference_request_body
      create_inference_request.content_bodies.build(
        role: "input"
      )
    end

    def build_upload(account: @account, creating_user: users(:system))
      bytes = "audio-bytes"
      account.content_uploads.new(
        creating_user: creating_user,
        file: create_uploaded_blob(bytes: bytes)
      )
    end

    def create_uploaded_blob(bytes:)
      ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new(bytes), filename: "clip.wav", content_type: "audio/wav"
      )
    end
end
