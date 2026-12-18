class RouteExistingAllTagsToMentions < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE notifications
      SET mention = TRUE, label = 'Mentioned you'
      WHERE source_type = 'Message'
        AND source_id IN (
          SELECT id FROM messages
          WHERE body ~* '(^|[^[:alnum:]_@])@all($|[^[:alnum:]_-])'
        )
    SQL
  end

  def down
    # Existing individual mentions cannot be distinguished from @all after backfill.
  end
end
