module PmAgent
  mattr_accessor :provider_factory, default: -> { Providers::OpenaiResponses.new }
  mattr_accessor :transcriber_factory, default: -> { Transcriber.new }

  def self.api_key = ENV["OPENAI_API_KEY"].presence || ENV["PM_AGENT_API_KEY"].presence
  def self.configured? = api_key.present?
  def self.base_url = ENV.fetch("OPENAI_BASE_URL", "https://api.openai.com/v1")
  def self.model = ENV.fetch("PM_AGENT_MODEL", "gpt-4.1-mini")
  def self.transcribe_model = ENV.fetch("PM_AGENT_TRANSCRIBE_MODEL", "gpt-4o-mini-transcribe")
  def self.monthly_turn_limit = ENV.fetch("PM_AGENT_MONTHLY_TURN_LIMIT", 300).to_i
end
