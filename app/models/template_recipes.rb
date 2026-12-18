# @impl REUSABLE_WORK.nesting
# Shared form boundary for studio templates and project creation.
module TemplateRecipes
  # @impl COLLABORATIVE_MENTIONS.identity
  def self.rows(input)
    return [] if input.nil?
    raise ArgumentError, "Use up to five child recipes" unless input.respond_to?(:values) && input.values.size <= 5
    input.values.select do |row|
      raise ArgumentError, "Invalid child recipe" unless row.is_a?(ActionController::Parameters) || row.is_a?(Hash)
      !(row[:template_id].blank? && row[:title].blank? && row[:count].to_s.in?([ "", "0" ]))
    end
  end

  def self.parse(input, studio:)
    rows(input).map do |row|
      template = Template.available_to(studio).find(row[:template_id])
      count = row[:count].to_s
      raise ArgumentError, "Child count must be a whole number from 0 to 10" unless count.match?(/\A\d+\z/) && count.to_i <= 10
      { "template_id" => template.id, "title" => row[:title].to_s.strip, "count" => count.to_i, "release_managed_by_parent" => row[:release_managed_by_parent] == "1" }
    end
  end
end
