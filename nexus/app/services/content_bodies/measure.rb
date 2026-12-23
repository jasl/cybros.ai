module ContentBodies
  # THE ONE MEASURE of a request's storage bytes: the canonical
  # size of each entry, summed — the number the seal judges
  # (`Replace#bound_refusal`), the composer's wall (`Runs::InputComposition::MAX_COMPOSED_BYTES`) and the preview's `storage`
  # line all read. One formula, one bound (`snapshot_bound`), so a preview
  # that says "within" is a seal that will not refuse. The stored
  # `content_bodies.byte_size` is a different fact — the bytes
  # `effective_text` answers — and stays the writer's own.
  #
  # Both dimensions take the body's bound: every entry alone and the
  # aggregate; a compiled entry is always larger than the accepted entry
  # it came from, so one bound serves both.
  module Measure
    module_function

    ENTRY_BOUND = :snapshot_bound
    BOUND = :composed_body_bound

    Measured = Data.define(:bytes, :bound, :refusal) do
      def within_bound? = refusal.nil?
    end

    # The entries as the seal writes them (`InputEntries.for`'s hashes).
    def call(entries)
      of_sizes(entries.map { |payload| Nexus::CanonicalJson.bytesize(payload) })
    end

    # Each individual entry must fit `snapshot_bound` (1 MiB), while the
    # multi-entry aggregate fits `composed_body_bound` (8 MiB, covering 1M+ token windows).
    def of_sizes(sizes)
      entry_bound = Nexus::SizeBounds.fetch(ENTRY_BOUND)
      agg_bound = Nexus::SizeBounds.fetch(BOUND)
      bytes = sizes.sum
      entry_ok = sizes.all? { |size| size <= entry_bound }
      agg_ok = bytes <= agg_bound
      within = entry_ok && agg_ok
      effective_bound = !entry_ok ? entry_bound : agg_bound
      Measured.new(bytes: bytes, bound: effective_bound, refusal: within ? nil : Nexus::SizeBounds::REJECTION)
    end
  end
end
