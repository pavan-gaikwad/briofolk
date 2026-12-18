class AlignStudioPersonEmails < ActiveRecord::Migration[8.1]
  def up
    rows = select_all(<<~SQL)
      SELECT people.id, people.studio_id, people.email_address,
             COALESCE(email_identities.address, people.email_address) AS desired_address
      FROM people
      LEFT JOIN memberships
        ON memberships.studio_id = people.studio_id AND memberships.user_id = people.user_id
      LEFT JOIN email_identities
        ON email_identities.owner_type = 'Membership'
       AND email_identities.owner_id = memberships.id
       AND email_identities.verified_at IS NOT NULL
      ORDER BY people.id
    SQL

    desired = rows.map do |row|
      [ row["id"].to_i, row["studio_id"].to_i, row["email_address"], row["desired_address"].to_s.strip.downcase ]
    end
    conflicts = desired.group_by { |(_, studio_id, _, address)| [ studio_id, address ] }.values.select { |group| group.size > 1 }
    if conflicts.any?
      ids = conflicts.flatten(1).map(&:first).sort.join(", ")
      raise ActiveRecord::MigrationError, "Studio person email alignment conflicts for person IDs: #{ids}"
    end

    desired.select { |(_, _, current, address)| current != address }.each do |id, _, _, _|
      execute "UPDATE people SET email_address = #{connection.quote("studio-clients-tmp-#{id}@example.invalid")} WHERE id = #{id}"
    end
    desired.select { |(_, _, current, address)| current != address }.each do |id, _, _, address|
      execute "UPDATE people SET email_address = #{connection.quote(address)}, updated_at = CURRENT_TIMESTAMP WHERE id = #{id}"
    end
  end

  def down
    # Active studio addresses cannot be reconstructed safely once identities change.
  end
end
