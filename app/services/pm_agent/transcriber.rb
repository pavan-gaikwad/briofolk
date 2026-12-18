# @impl PM_ASSISTANT.voice
class PmAgent::Transcriber
  include PmAgent::Http

  class InvalidAudioError < ArgumentError; end
  class EmptyTranscriptError < StandardError; end

  FORMATS = { "audio/webm" => "webm", "audio/mp4" => "mp4", "audio/mpeg" => "mp3",
    "audio/ogg" => "ogg", "audio/wav" => "wav", "audio/x-m4a" => "m4a" }.freeze
  MAX_BYTES = 10.megabytes

  def initialize(http_requester: nil)
    @http_requester = http_requester || method(:request_http)
  end

  def call(upload)
    raise InvalidAudioError, "Audio upload required" unless upload.respond_to?(:read) && upload.respond_to?(:content_type)
    mime = upload.content_type.to_s.partition(";").first.strip.downcase
    extension = FORMATS.fetch(mime) { raise InvalidAudioError, "Unsupported audio format" }
    upload.rewind
    audio = upload.read(MAX_BYTES + 1)
    raise InvalidAudioError, "Audio is empty" if audio.nil? || audio.empty?
    raise InvalidAudioError, "Audio exceeds 10 MB" if audio.bytesize > MAX_BYTES

    boundary = SecureRandom.hex(24)
    body = +"--#{boundary}\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\n#{PmAgent.transcribe_model}\r\n".b
    body << "--#{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.#{extension}\"\r\n"
    body << "Content-Type: #{mime}\r\n\r\n" << audio.b << "\r\n--#{boundary}--\r\n"
    text = nil
    ActiveRecord::Base.connection_pool.release_connection
    post("audio/transcriptions", "multipart/form-data; boundary=#{boundary}", body) do |response|
      text = JSON.parse(response.body)["text"]
    end
    raise EmptyTranscriptError, "No speech detected" unless text.is_a?(String) && text.present?
    { text: text.squish, modality: "voice" }
  rescue JSON::ParserError
    raise Error, "Invalid transcription response", cause: nil
  end
end
