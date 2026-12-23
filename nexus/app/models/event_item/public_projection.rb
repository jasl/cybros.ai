class EventItem::PublicProjection
  def self.render(item)
    {
      public_id: item.public_id,
      sequence: item.sequence,
      cursor: EventItem::ReplayCursor.encode(item.sequence, host_type: item.host_type),
      type: item.item_type,
      resource: {
        type: Nexus::RealtimeStreams.resource_type(item.host),
        public_id: item.host.public_id,
      },
      occurred_at: item.occurred_at.iso8601(3),
      payload: item.payload,
    }
  end
end
