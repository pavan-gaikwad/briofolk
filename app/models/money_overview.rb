# @impl MONEY_TRACKING.rollups
class MoneyOverview
  attr_reader :entries

  def initialize(entries, project_ids: nil)
    @entries = entries.to_a
    @project_ids = project_ids
  end

  def totals
    costs = entries.select { |entry| entry.direction == "cost" }
    income = entries.select { |entry| entry.direction == "income" }
    committed = costs.sum { |entry| value(entry, :committed) || 0 }
    received = income.sum { |entry| value(entry, :paid) }
    { planned: costs.sum { |entry| value(entry, :planned) || 0 }, committed: committed,
     paid: costs.sum { |entry| value(entry, :paid) }, outstanding: costs.sum { |entry| value(entry, :outstanding) },
     expected: income.sum { |entry| value(entry, :committed) || 0 }, received: received,
     recover: committed - received }
  end
  private
    def value(entry, key)
      return entry.scoped_amounts(@project_ids)[key] if @project_ids
      case key
      when :committed then entry.committed_value
      when :planned then entry.planned_amount
      when :paid then entry.paid
      when :outstanding then entry.outstanding
      end
    end
end
