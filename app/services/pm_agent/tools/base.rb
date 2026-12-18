class PmAgent::Tools::Base
  include PmAgent::Errors
  include Rails.application.routes.url_helpers

  STRING = { type: "string" }.freeze
  ID = { type: [ "string", "integer" ] }.freeze
  VERSION = { type: "integer", minimum: 0 }.freeze
  BOOL = { type: "boolean" }.freeze

  def self.object(properties, required = [])
    { type: "object", properties: properties, required: required.map(&:to_s), additionalProperties: false }
  end

  def self.list(items) = { type: "array", items: items, minItems: 1 }
  def self.choice(*values) = { type: "string", enum: values }
  def self.nullable(schema) = schema.merge(type: Array(schema[:type]) + [ "null" ])

  def self.describe(description, properties, required = [])
    @schema = { type: "function", name: name.demodulize.underscore, description: description, strict: false,
      parameters: object(properties, required) }
  end

  class << self
    attr_reader :schema
  end

  attr_reader :context, :args, :project
  delegate :studio, :user, to: :context

  def initialize(context, arguments, confirmed)
    @context, @args, @confirmed = context, arguments, confirmed
    @project = context.find_project!(args[:project_id]) if args[:project_id]
  end

  def lookup(scope, id)
    scope.klass.locate_public(scope, id) || raise(TerminalError)
  end

  def check_version!(record, version)
    raise RetryableError, "Refresh the item and supply its current lock_version" unless record.lock_version == version
  end

  def validate!(record)
    record.plan_actor = user if record.respond_to?(:plan_actor=)
    record.validate!
    record
  end

  def confirmation(summary, details)
    return if @confirmed
    thread = context.thread
    token = thread.issue_confirmation!(tool_name: self.class.schema[:name], arguments: args, summary: summary, details: details)
    # Return normally from the transaction so the pending card commits.
    throw :pending_card, ConfirmationRequired.new(token, thread.pending_confirmation)
  end

  def item(record)
    owner = record.is_a?(Project) ? record : record.try(:project)
    url = case record
    when Person then studio_person_path(studio, record)
    when Template then studio_templates_path(studio)
    when Task then studio_project_task_path(studio, owner, record)
    when BoardPost then studio_project_board_post_path(studio, owner, record)
    when Decision then studio_project_decision_path(studio, owner, record)
    else owner ? studio_project_path(studio, owner) : studio_path(studio)
    end
    { public_id: record.public_id, label: record.public_label, url: url,
      lock_version: record.try(:lock_version) }.compact
  end

  def result(records, mutated: true)
    { items: Array.wrap(records).map { |record| item(record) }, mutated: mutated }
  end
end
