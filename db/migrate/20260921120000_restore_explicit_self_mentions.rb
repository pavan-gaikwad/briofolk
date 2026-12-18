class RestoreExplicitSelfMentions < ActiveRecord::Migration[8.1]
  def up
    # Restore inbox entries without emailing historical messages.
    execute <<~SQL
      INSERT INTO notifications (studio_id, user_id, source_type, source_id, event_key, label, mention, suppressed_at, created_at, updated_at)
      SELECT projects.studio_id, messages.user_id, 'Message', messages.id,
        'Message:' || messages.id, 'Mentioned you', TRUE, CURRENT_TIMESTAMP, messages.created_at, CURRENT_TIMESTAMP
      FROM messages
      JOIN conversations ON conversations.id = messages.conversation_id
      JOIN projects ON projects.id = conversations.project_id
      JOIN memberships ON memberships.studio_id = projects.studio_id AND memberships.user_id = messages.user_id
      JOIN people ON people.studio_id = projects.studio_id AND people.user_id = messages.user_id
      WHERE messages.mentions @> jsonb_build_array(jsonb_build_object('person_id', people.id))
      ON CONFLICT DO NOTHING
    SQL
    execute <<~SQL
      INSERT INTO notifications (studio_id, engagement_id, source_type, source_id, event_key, label, mention, suppressed_at, created_at, updated_at)
      SELECT projects.studio_id, engagements.id, 'Message', messages.id,
        'Message:' || messages.id, 'Mentioned you', TRUE, CURRENT_TIMESTAMP, messages.created_at, CURRENT_TIMESTAMP
      FROM messages
      JOIN conversations ON conversations.id = messages.conversation_id
      JOIN projects ON projects.id = conversations.project_id
      JOIN engagements ON engagements.id = messages.engagement_id
      WHERE engagements.closed_at IS NULL AND engagements.access_until > CURRENT_TIMESTAMP
        AND engagements.accepted_at IS NOT NULL
        AND (conversations.engagement_id = engagements.id OR (conversations.project_chat AND EXISTS (
          SELECT 1 FROM engagement_projects WHERE engagement_id = engagements.id AND project_id = projects.id
        )))
        AND messages.mentions @> jsonb_build_array(jsonb_build_object('person_id', engagements.person_id))
      ON CONFLICT DO NOTHING
    SQL
  end

  def down
    # Restored inbox history is retained.
  end
end
