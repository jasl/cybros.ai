class EventItem::ReplayCursor
  PREFIX = "cvei".freeze
  INFERENCE_PREFIX = "osei".freeze
  MalformedCursor = Nexus::ReplayCursor::MalformedCursor
  CODEC = Nexus::ReplayCursor.new(prefix: PREFIX)
  INFERENCE_CODEC = Nexus::ReplayCursor.new(prefix: INFERENCE_PREFIX)

  def self.encode(sequence, host_type: nil)
    host_type == "InferenceRequest" ? INFERENCE_CODEC.encode(sequence) : CODEC.encode(sequence)
  end

  def self.decode(value, host_type: nil)
    host_type == "InferenceRequest" ? INFERENCE_CODEC.decode(value) : CODEC.decode(value)
  end

  class InferenceRequest
    MalformedCursor = Nexus::ReplayCursor::MalformedCursor

    def self.encode(sequence) = INFERENCE_CODEC.encode(sequence)
    def self.decode(value) = INFERENCE_CODEC.decode(value)
  end
end
