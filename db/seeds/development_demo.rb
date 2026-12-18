abort "Demo data is only for local development" unless Rails.env.development?

email = "demo@example.com"
password = "BriofolkDemo2026!"

ActiveRecord::Base.transaction do
  user = User.find_or_create_by!(email_address: email) do |record|
    record.assign_attributes(name: "Demo Owner", password: password, password_confirmation: password)
  end
  studio = user.studios.find_by(name: "Demo Studio") || Studio.create!(name: "Demo Studio", time_zone: "Chennai")
  studio.memberships.find_or_create_by!(user: user)
  owner = studio.people.find_by!(user: user)
  today = studio.today
  Template.install_starters!

  [
    [ "After Hours EP", "After Hours Audio", "Produce and release a three-song EP.", 90000 ],
    [ "Fieldwork Brand Launch", "Fieldwork Design", "Deliver a visual identity and launch campaign.", 60000 ],
    [ "Studio Website", "Fieldwork Design", "Publish a portfolio that makes booking the studio easy.", 30000 ]
  ].each_with_index do |(title, client_name, mission, budget), index|
    client = studio.clients.find_or_create_by!(name: client_name) { |record| record.notes = "Sample client for local testing." }
    studio.people.find_or_create_by!(email_address: "client#{index + 1}@example.com") do |person|
      person.assign_attributes(name: "Client Contact #{index + 1}", client: client, notes: "Sample client contact.")
    end
    project = studio.projects.find_or_create_by!(title: title) do |record|
      record.assign_attributes(client: client, mission: mission, budget_amount: budget,
        target_on: today + 21 + index * 7, plan_actor: user, tags: [ "demo" ],
        done_when_text: "Client approves the final work\nFinal files are handed over")
    end
    [ [ "Discovery", "complete" ], [ "Production", "active" ], [ "Delivery", "not_started" ] ].each_with_index do |(name, status), position|
      phase = project.phases.find_or_create_by!(title: name) do |record|
        record.assign_attributes(position: position, status: status, starts_on: today + position * 7 - 7,
          target_on: today + position * 7, plan_actor: user)
      end
      project.tasks.find_or_create_by!(title: [ "Confirm the brief", "Prepare first draft", "Package final files" ][position]) do |task|
        task.assign_attributes(phase: phase, assignee: owner, position: position,
          description: "Sample task: review the project mission and record your progress here.",
          status: [ "done", "in_progress", "todo" ][position], target_on: today + position * 7 - 2, plan_actor: user)
      end
    end
    project.milestones.find_or_create_by!(title: "Client review") do |record|
      record.assign_attributes(target_on: today + 5, plan_actor: user)
    end
    deliverable = project.deliverables.find_or_create_by!(title: "First draft") do |record|
      record.assign_attributes(phase: project.phases.find_by!(title: "Production"), target_on: today + 3, plan_actor: user)
    end
    if deliverable.submissions.empty? && deliverable.status == "requested"
      deliverable.submit!({ user: user, body: "First draft is ready for feedback. This is sample content." },
        artifacts: [ Artifact.new(url: "https://example.com/demo/project-#{project.id}/draft") ])
    end
    project.deliverables.find_or_create_by!(title: "Final handover") do |record|
      record.assign_attributes(target_on: today + 21, plan_actor: user)
    end
    project.money_entries.find_or_create_by!(title: "Production costs") do |record|
      record.assign_attributes(direction: "cost", planned_amount: budget / 3, committed_amount: budget / 4,
        due_on: today - 1, actor: user)
    end
    income = project.money_entries.find_or_create_by!(title: "Project fee") do |record|
      record.assign_attributes(direction: "income", planned_amount: budget, committed_amount: budget,
        due_on: today + 7, actor: user)
    end
    unless income.settlements.exists?(request_key: "00000000-0000-4000-8000-000000000001")
      income.settle!({ amount: budget / 2, occurred_on: today, reference: "Sample deposit", request_key: "00000000-0000-4000-8000-000000000001" }, actor: user)
    end
    Conversation.group_for(project).messages.find_or_create_by!(user: user, body: "Welcome to #{title}. Use this chat to share progress and feedback.")
    project.artifacts.find_or_create_by!(url: "https://example.com/demo/project-#{project.id}/brief")

    raise "Incomplete demo project: #{title}" unless project.tasks.count >= 3 && project.deliverables.count >= 2 && project.money_entries.count >= 2
  end
end

puts "Demo Studio ready. Sign in as #{email} using the password documented in README.md (unless you changed it)."
