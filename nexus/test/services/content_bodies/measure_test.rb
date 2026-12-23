require "test_helper"

# THE ONE MEASURE: the seal, the composer and the preview read one formula for a request's storage
# bytes — the canonical size of each entry, summed, against `snapshot_bound` — so a preview that
# says "within" is a seal that will not refuse, and a composition the wall refuses is one the
# preview would have shown over.
class ContentBodies::MeasureTest < ActiveSupport::TestCase
  ENTRIES = [
    { "role" => "user", "parts" => [{ "type" => "text", "text" => "one" }] },
    { "role" => "assistant", "parts" => [{ "type" => "text", "text" => "two" }] },
  ].freeze

  test "the bytes are the canonical entries summed, against the snapshot bound" do
    measured = ContentBodies::Measure.call(ENTRIES)

    assert_equal ENTRIES.sum { |entry| Nexus::CanonicalJson.bytesize(entry) }, measured.bytes
    assert_equal Nexus::SizeBounds.fetch(:composed_body_bound), measured.bound
    assert_predicate measured, :within_bound?
    assert_nil measured.refusal
    assert_equal 0, ContentBodies::Measure.call([]).bytes
  end

  test "the seal's number is the measure's" do
    inference_request = InferenceRequest.create!(account: accounts(:cybros), workspace: workspaces(:shared),
      creating_user: users(:member), workload: "text_generation")
    result = ContentBodies::Replace.call(owner: inference_request, role: "input", entries: ENTRIES, seal: true)
    assert_predicate result, :accepted?

    sizes = ENTRIES.map { |entry| Nexus::ContentAddress.for(account_id: inference_request.account_id, payload: entry).byte_size }
    assert_equal ContentBodies::Measure.call(ENTRIES).bytes, sizes.sum, "the addressed bytes ARE the measure's"
    assert_equal sizes.sum + ENTRIES.length - 1, result.body.byte_size,
      "the stored byte_size is the effective text's — the same sum plus the newline joins — never a third formula"
  end

  test "over the bound in aggregate or in one entry is the bound's typed rejection, and the sum still answers" do
    entry_bound = Nexus::SizeBounds.fetch(:snapshot_bound)
    agg_bound = Nexus::SizeBounds.fetch(:composed_body_bound)
    huge = { "role" => "user", "parts" => [{ "type" => "text", "text" => "x" * entry_bound }] }

    one = ContentBodies::Measure.call([huge])
    assert_not_predicate one, :within_bound?
    assert_equal Nexus::SizeBounds::REJECTION, one.refusal
    assert_operator one.bytes, :>, entry_bound, "the number is still reported — a preview shows the overflow"

    chunk = { "role" => "user", "parts" => [{ "type" => "text", "text" => "x" * (entry_bound - 200) }] }
    assert_predicate ContentBodies::Measure.call([chunk]), :within_bound?
    aggregate = ContentBodies::Measure.call(Array.new((agg_bound / (entry_bound - 200)) + 2, chunk))
    assert_not_predicate aggregate, :within_bound?, "entries under 1 MiB each still refuse once aggregate exceeds 8 MiB"
  end
end
