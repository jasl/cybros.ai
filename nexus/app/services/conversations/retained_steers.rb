module Conversations
  module RetainedSteers
    ROLE = "steers".freeze
    PAGE_SIZE = 100

    module_function

    def archive(run)
      variant = run.variant
      return if variant.nil? || variant.content_bodies.exists?(role: ROLE)

      collected_entries = []
      upload_ids = []
      bytes = 0
      bodies = 0
      rounds = run.tasks.where(type: Tasks::ModelTask.sti_name)
        .where("continuation_source IS DISTINCT FROM ?", Tasks::ModelTask::BRANCH)
      rounds.includes(:content_bodies).find_each(batch_size: PAGE_SIZE) do |round|
        source = round.content_bodies.find { |candidate| candidate.role == ROLE }
        next unless source

        collected_entries.concat(source.entry_payloads)
        upload_ids.concat(source.content_body_uploads.pluck(:content_upload_id))
        bytes += source.byte_size.to_i
        bodies += 1
      end
      return if bodies.zero?

      body = variant.content_bodies.create!(
        account: variant.account,
        role: ROLE,
        entries: collected_entries,
        byte_size: bytes + bodies - 1,
        sealed_at: Time.current
      )
      if upload_ids.any?
        rows = upload_ids.uniq.map { |upload_id| { content_body_id: body.id, content_upload_id: upload_id } }
        ContentBodyUpload.insert_all(rows)
      end
      body
    end

    def messages(variant_id, limit: PAGE_SIZE)
      messages_by_variant([variant_id], limit: limit).fetch(variant_id, [])
    end

    def messages_by_variant(variant_ids, limit: PAGE_SIZE)
      ContentBody.where(variant_id: variant_ids, role: ROLE).each_with_object({}) do |body, acc|
        slice = body.entry_payloads.last(limit)
        acc[body.variant_id] = Array(Nexus::InputEntries.from(entries: slice, workload: "text_generation"))
      end
    end
  end
end
