class PreservePmAssistantRunUsage < ActiveRecord::Migration[8.1]
  def change
    change_column_null :pm_assistant_runs, :pm_assistant_thread_id, true
  end
end
