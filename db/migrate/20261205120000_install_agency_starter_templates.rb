class InstallAgencyStarterTemplates < ActiveRecord::Migration[8.1]
  def up
    Template.reset_column_information
    Template.install_starters!
  end

  def down
    # Projects may still reference these shared starters.
  end
end
