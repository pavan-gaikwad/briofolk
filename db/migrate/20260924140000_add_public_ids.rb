class AddPublicIds < ActiveRecord::Migration[8.1]
  TABLES = %w[studios memberships clients people templates projects project_memberships tasks artifacts decisions money_entries engagements conversations deliverables phases milestones work_dependencies notifications invitations].freeze

  def up
    TABLES.each { |table| add_column table, :public_id, :string }
    TABLES.each { |table| backfill(table) }
    TABLES.each do |table|
      change_column_null table, :public_id, false
      add_index table, :public_id, unique: true
    end
  end

  def down
    TABLES.each do |table|
      remove_index table, :public_id
      remove_column table, :public_id
    end
  end

  private
    def backfill(table)
      taken = {}
      select_values("SELECT id FROM #{quote_table_name(table)}").each do |id|
        public_id = unused_public_id(taken)
        taken[public_id] = true
        update "UPDATE #{quote_table_name(table)} SET public_id = #{quote(public_id)} WHERE id = #{quote(id)}"
      end
    end

    def unused_public_id(taken)
      alphabet = [ *"a".."z", *"0".."9" ]
      8.times do
        candidate = ("a".."z").to_a.sample + Array.new(7) { alphabet.sample }.join
        return candidate unless taken[candidate]
      end
      raise "Could not assign a public id"
    end
end
