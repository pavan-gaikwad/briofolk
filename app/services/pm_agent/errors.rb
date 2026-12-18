module PmAgent::Errors
  class RetryableError < StandardError; end
  class TerminalError < StandardError
    def initialize = super("Resource unavailable")
  end
  class ConfirmationRequired < StandardError
    attr_reader :token, :tool_name, :summary, :details, :expires_at

    def initialize(token, payload)
      @token = token
      @tool_name, @summary, @details, @expires_at = payload.values_at("tool_name", "summary", "details", "expires_at")
      super(@summary)
    end
  end
end
