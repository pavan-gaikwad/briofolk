# @impl MONEY_TRACKING.ui
module MoneyEntriesHelper
  def money_amount(value)
    value.nil? ? "—" : "#{@studio.currency} #{number_with_precision(value, precision: 2, delimiter: ',')}"
  end

  def money_title(entry)
    entry.engagement&.role || entry.title
  end
end
