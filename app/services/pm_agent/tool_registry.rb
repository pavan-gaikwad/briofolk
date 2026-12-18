# @impl PM_ASSISTANT.policy
class PmAgent::ToolRegistry
  NAMES = %w[search_tools inspect_workspace inspect_project create_or_edit_tasks complete_or_reopen_tasks
    manage_subtasks manage_phases move_or_reorder_tasks create_project_from_template manage_dependencies
    draft_board_post record_decision delete_or_archive_work].freeze

  def self.eager(context:)
    names = NAMES.first(3)
    names << "create_or_edit_tasks" if context.focus.values_at("project_id", "task_id").any?(&:present?)
    names.map { |name| tool(name).schema }
  end

  def self.search(query)
    terms = query.downcase.scan(/[a-z0-9]+/)
    NAMES.drop(3).map { |name| tool(name).schema }.select do |schema|
      terms.all? { |term| "#{schema[:name]} #{schema[:description]}".downcase.include?(term) }
    end
  end

  def self.execute(name, context:, arguments:, confirmed: false)
    klass = tool(name)
    validate_input!(arguments, klass.schema[:parameters])
    output = ActiveRecord::Base.transaction(requires_new: true) do
      context.studio.lock! unless NAMES.first(3).include?(name)
      context.authorize!
      Current.set(session: Session.new(user: context.user)) do
        catch(:pending_card) { klass.new(context, arguments.deep_symbolize_keys, confirmed.equal?(true)).call }
      end
    end
    raise output if output.is_a?(PmAgent::Errors::ConfirmationRequired)
    output
  rescue ActiveRecord::RecordNotFound
    raise PmAgent::Errors::TerminalError
  rescue ActiveRecord::StaleObjectError, ActiveRecord::Deadlocked
    raise PmAgent::Errors::RetryableError, "Refresh the item and retry with its current lock_version"
  rescue ActiveRecord::RecordInvalid => e
    raise PmAgent::Errors::RetryableError, e.record.errors.full_messages.to_sentence
  rescue KeyError, Date::Error, ActiveRecord::RecordNotUnique, ActiveRecord::RecordNotDestroyed
    raise PmAgent::Errors::RetryableError, "Invalid or conflicting tool arguments"
  end

  def self.tool(name)
    raise PmAgent::Errors::TerminalError unless NAMES.include?(name)
    PmAgent::Tools.const_get(name.camelize, false)
  end

  # The same closed schemas drive discovery and Ruby validation. In particular, strings
  # such as "true" cannot reach Rails' permissive boolean casting.
  def self.validate_input!(value, schema)
    valid = case value
    when Hash
      keys = value.keys.map(&:to_s)
      Array(schema[:type]).include?("object") && keys.uniq == keys &&
        (keys - schema[:properties].keys.map(&:to_s)).empty? && (schema[:required] - keys).empty? &&
        value.all? { |key, child| validate_input!(child, schema[:properties].fetch(key.to_sym)) }
    when Array
      schema[:type] == "array" && value.any? && value.all? { |child| validate_input!(child, schema[:items]) }
    when String then Array(schema[:type]).include?("string") && (!schema[:enum] || schema[:enum].include?(value))
    when Integer then Array(schema[:type]).include?("integer") && value >= schema.fetch(:minimum, value)
    when true, false then schema[:type] == "boolean"
    when nil then Array(schema[:type]).include?("null")
    end
    raise PmAgent::Errors::RetryableError, "Arguments do not match the tool schema" unless valid
    true
  end
  private_class_method :tool, :validate_input!
end
