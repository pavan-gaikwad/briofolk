# @covers PM_ASSISTANT.voice
require "test_helper"

class PmAgentTranscriberTest < ActiveSupport::TestCase
  Upload = Class.new(StringIO) { attr_accessor :content_type }

  def audio(mime, bytes)
    Upload.new(bytes).tap { |file| file.content_type = mime }
  end

  test "multipart upload stays in memory and releases connection before the request" do
    released = false
    disk_calls = []
    trace = TracePoint.new(:call, :c_call) do |event|
      released = true if event.method_id == :release_connection && event.self == ActiveRecord::Base.connection_pool
      disk_calls << event.method_id if event.self == Tempfile && %i[new create open].include?(event.method_id)
    end
    formats = %w[audio/webm;codecs=opus audio/mp4 audio/mpeg audio/ogg audio/wav audio/x-m4a]
    formats.each do |mime|
      released = false
      upload = audio(mime, "\xFF\x00raw".b)
      requester = lambda do |uri, request, &receive|
        assert released
        assert_equal "#{PmAgent.base_url}/audio/transcriptions", uri.to_s
        boundary = request["Content-Type"].split("boundary=").last
        assert request.body.start_with?("--#{boundary}\r\n")
        assert request.body.end_with?("\r\n--#{boundary}--\r\n")
        assert_includes request.body, "name=\"model\"\r\n\r\n#{PmAgent.transcribe_model}"
        assert_includes request.body, "name=\"file\"; filename=\"audio."
        assert_includes request.body, "Content-Type: #{mime.split(";").first}\r\n\r\n".b + upload.string
        receive.call(Struct.new(:code, :body).new("200", { text: "  make\n a task " }.to_json))
      end
      result = trace.enable { PmAgent::Transcriber.new(http_requester: requester).call(upload) }
      assert_equal({ text: "make a task", modality: "voice" }, result)
    end
    assert_empty disk_calls
  end

  test "rejects missing empty oversize and unsupported uploads before HTTP" do
    adapter = PmAgent::Transcriber.new(http_requester: ->(*) { flunk "unexpected HTTP" })
    [ nil, audio("audio/mp4", ""), audio("text/plain", "x"), audio("audio/wav", "x" * (10.megabytes + 1)) ].each do |upload|
      assert_raises(PmAgent::Transcriber::InvalidAudioError) { adapter.call(upload) }
    end
  end

  test "accepts exactly 10 MiB and reports empty speech" do
    requester = ->(_uri, _request, &receive) { receive.call(Struct.new(:code, :body).new("200", { text: " \n" }.to_json)) }
    assert_raises(PmAgent::Transcriber::EmptyTranscriptError) do
      PmAgent::Transcriber.new(http_requester: requester).call(audio("audio/wav", "x" * 10.megabytes))
    end
  end
end
