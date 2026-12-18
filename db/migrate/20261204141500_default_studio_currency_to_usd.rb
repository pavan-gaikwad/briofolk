class DefaultStudioCurrencyToUsd < ActiveRecord::Migration[8.1]
  def change
    change_column_default :studios, :currency, from: "INR", to: "USD"
    change_column_default :engagements, :currency, from: "INR", to: "USD"
  end
end
