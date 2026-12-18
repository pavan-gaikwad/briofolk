module PmAgentTestDoubles
  class ScriptedProvider
    attr_reader :requests

    def initialize(*steps)
      @steps = steps
      @requests = []
    end

    def call(input:, tools:, on_delta:)
      requests << [ JSON.parse(input.to_json), tools.pluck(:name) ]
      raise "Unexpected model request" if @steps.empty?
      step = @steps.shift
      step.respond_to?(:call) ? step.call(on_delta) : step
    end
  end

  class FakeTranscriber
    def initialize(text)
      @text = text
    end

    def call(_upload) = { text: @text, modality: "voice" }
  end

  # Process-wide factories also reach a Capybara server running on a separate thread.
  def with_pm_agent_doubles(provider:, transcriber:)
    previous = [ PmAgent.provider_factory, PmAgent.transcriber_factory ]
    PmAgent.provider_factory = -> { provider }
    PmAgent.transcriber_factory = -> { transcriber }
    yield
  ensure
    PmAgent.provider_factory, PmAgent.transcriber_factory = previous
  end
end
