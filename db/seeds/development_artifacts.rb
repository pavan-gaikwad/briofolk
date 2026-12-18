abort "Sample artifacts are only for local development" unless Rails.env.development?

studios = Studio.where(name: [ "Local Test", "Demo · After Hours Audio", "Demo · Fieldwork Design" ])
Project.where(studio: studios).find_each do |project|
  samples = {
    "sample-project-brief.txt" => "#{project.title}\n\nSample project brief\n\nPurpose: #{project.mission.presence || 'Create and deliver the agreed project work.'}\n\nAudience: Project team and reviewers.\nNext step: Agree the creative direction and prepare the first draft.\n\nThis is sample data for testing files and links.\n",
    "sample-handover-checklist.txt" => "#{project.title}\n\nSample handover checklist\n\n[ ] Review final files\n[ ] Confirm filenames and versions\n[ ] Check external link permissions\n[ ] Collect feedback\n[ ] Share approved deliverables\n\nThis is sample data for testing files and links.\n"
  }
  samples.each do |filename, content|
    next if project.artifacts.joins(file_attachment: :blob).where(active_storage_blobs: { filename: filename }).exists?

    artifact = project.artifacts.new
    artifact.file.attach(io: StringIO.new(content), filename: filename, content_type: "text/plain")
    artifact.save!
  end
  [ "https://drive.google.com/", "https://example.com/sample-projects/#{project.id}/references" ].each do |url|
    project.artifacts.find_or_create_by!(url: url)
  end

  raise "Sample files missing for #{project.title}" unless samples.keys.all? do |filename|
    project.artifacts.with_attached_file.any? { |artifact| artifact.file.attached? && artifact.file.filename.to_s == filename && artifact.file.download.b == samples.fetch(filename).b }
  end
  puts "#{project.title}: #{project.artifacts.count} files and links"
end
