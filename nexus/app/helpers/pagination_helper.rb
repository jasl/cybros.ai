module PaginationHelper
  def inventory_filters(*keys)
    allowed = params.slice(:inventory).permit(inventory: [*keys, :page]).to_h
    filters = Hash.try_convert(allowed["inventory"]) || {}
    page = Integer(filters.delete("page").to_s, 10, exception: false)
    filters["page"] = page if page&.positive?
    filters
  end

  def pagination_nav(pagy, aria_label:)
    return if pagy.last <= 1 && pagy.page <= pagy.last

    series = pagy.data_hash(data_keys: [:series]).fetch(:series)

    tag.nav(class: "flex w-full max-w-full flex-wrap items-center justify-between gap-2 @2xl/pagination:w-auto", aria: { label: aria_label }) do
      safe_join([
        pagination_direction(t("pagination.previous"), (pagy.page_url(pagy.previous) if pagy.previous), rel: "prev"),
        *series.map { |item| pagy_series_item(pagy, item) },
        pagination_direction(t("pagination.next"), (pagy.page_url(pagy.next) if pagy.next), rel: "next"),
      ])
    end
  end

  def pagination_direction(label, path, rel:)
    icon = rel == "prev" ? "heroicons--arrow-left-16-solid" : "heroicons--arrow-right-16-solid"
    arrow = tag.span(class: "iconify #{icon} size-4 shrink-0", aria: { hidden: true })
    content = safe_join(rel == "prev" ? [arrow, label] : [label, arrow])
    if path
      link_to(content, path, class: "action-quiet", rel:, aria: { label: })
    else
      tag.a(content, class: "action-quiet cursor-default opacity-50", role: "link", aria: { disabled: true, label: })
    end
  end

  private

    def pagy_series_item(pagy, item)
      case item
      when Integer
        link_to(item.to_s, pagy.page_url(item), class: "action-quiet hidden min-w-9 @2xl/pagination:inline-flex")
      when String
        tag.span(
          item,
          class: "action-quiet hidden min-w-9 cursor-default bg-zinc-950/5 @2xl/pagination:inline-flex dark:bg-white/10",
          aria: { current: "page" }
        )
      when :gap
        tag.span("…", class: "hidden w-9 text-center text-sm/6 @2xl/pagination:block", role: "separator")
      else
        raise Pagy::InternalError,
          "expected pagination item to be an Integer, String, or :gap; got #{item.inspect}"
      end
    end
end
