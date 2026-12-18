(() => {
  const ASSIGNEES = [
    { label: "You · Core", tone: "" },
    { label: "Maya · Freelancer", tone: "is-freelancer" },
    { label: "Acme · Client", tone: "is-client" },
    { label: "Sam · Core", tone: "" }
  ]

  const GUIDE_STEPS = [
    {
      door: "core",
      title: "Source-available project management for agencies",
      html: "Run core staff, freelancers, and clients in one <mark>source-available workspace</mark> with a built-in AI PM agent. Try a task below."
    },
    {
      door: "freelancer",
      title: "Private freelancer links at $0 per guest",
      html: "Send Maya a private link. She opens her brief, assigned tasks, and $2,400 fee in her browser while your studio budget stays private."
    },
    {
      door: "client",
      title: "One-click client approvals",
      html: "Send Acme Co. a review link showing only shared deliverables. Click <strong>Approve</strong> below to log a permanent decision with a timestamp."
    },
    {
      door: "core",
      title: "Private budgets and margins",
      html: "Track the $18,000 client budget, $6,400 in freelancer fees, and $11,600 studio margin beside the work. Guests never see these numbers."
    },
    {
      door: "more",
      title: "Built for daily agency delivery",
      html: "Includes templates, dependencies, private projects, search, and a voice-and-text <strong>AI PM agent</strong>. Self-host free or get in touch."
    }
  ]

  const DOOR_TO_STEP = { core: 0, freelancer: 1, client: 2, more: 4 }

  const stage = document.querySelector("[data-landing-card]")
  if (!stage) return

  const doorTabs = [...stage.querySelectorAll("[data-door-tab]")]
  const panels = [...stage.querySelectorAll("[data-door-panel]")]
  const spotlights = [...stage.querySelectorAll("[data-spotlight-step]")]
  const taskList = stage.querySelector("[data-task-list]")
  const progress = stage.querySelector("[data-progress]")
  const addForm = stage.querySelector("[data-add-form]")
  const newTaskInput = stage.querySelector("[data-new-task-input]")
  const approveButton = stage.querySelector("[data-approve-button]")
  const approvalStatus = stage.querySelector("[data-approval-status]")
  const guideCounter = stage.querySelector("[data-guide-counter]")
  const guideTitle = stage.querySelector("[data-guide-title]")
  const guideCopy = stage.querySelector("[data-guide-copy]")
  const guidePrev = stage.querySelector("[data-guide-prev]")
  const guideNext = stage.querySelector("[data-guide-next]")

  let stepIndex = 0
  let approved = false

  function updateProgress() {
    if (!taskList || !progress) return
    const items = [...taskList.querySelectorAll("[data-task-item]")]
    const done = items.filter((row) => row.classList.contains("is-done")).length
    progress.textContent = `${done} / ${items.length} done`
  }

  function activateDoor(door) {
    doorTabs.forEach((tab) => {
      const active = tab.dataset.door === door
      tab.classList.toggle("is-active", active)
      tab.setAttribute("aria-selected", active ? "true" : "false")
    })
    panels.forEach((panel) => {
      const active = panel.dataset.door === door
      panel.classList.toggle("is-active", active)
      panel.setAttribute("aria-hidden", active ? "false" : "true")
      panel.inert = !active
    })
  }

  function renderStep(index) {
    stepIndex = index
    const step = GUIDE_STEPS[index]
    activateDoor(step.door)

    if (guideCounter) guideCounter.textContent = `${index + 1} / ${GUIDE_STEPS.length}`
    if (guideTitle) guideTitle.textContent = step.title
    if (guideCopy) guideCopy.innerHTML = step.html
    if (guideNext) guideNext.textContent = index === GUIDE_STEPS.length - 1 ? "Replay" : "Next"

    spotlights.forEach((zone) => {
      zone.classList.toggle("is-spotlight", Number(zone.dataset.spotlightStep) === index)
    })
  }

  function toggleRow(button, trackProgress) {
    const row = button.closest(".pm-task-row")
    if (!row) return
    const done = button.getAttribute("aria-checked") !== "true"
    button.setAttribute("aria-checked", done ? "true" : "false")
    row.classList.toggle("is-done", done)
    if (trackProgress) updateProgress()
  }

  function cycleAssignee(button) {
    const nextIndex = (Number(button.dataset.assigneeIndex || 0) + 1) % ASSIGNEES.length
    const next = ASSIGNEES[nextIndex]
    button.dataset.assigneeIndex = String(nextIndex)
    button.textContent = next.label
    button.classList.remove("is-freelancer", "is-client")
    if (next.tone) button.classList.add(next.tone)
  }

  if (guidePrev) {
    guidePrev.addEventListener("click", () => {
      renderStep((stepIndex - 1 + GUIDE_STEPS.length) % GUIDE_STEPS.length)
    })
  }

  if (guideNext) {
    guideNext.addEventListener("click", () => {
      renderStep((stepIndex + 1) % GUIDE_STEPS.length)
    })
  }

  doorTabs.forEach((tab) => {
    tab.addEventListener("click", () => {
      const door = tab.dataset.door
      const mapped = DOOR_TO_STEP[door]
      if (mapped !== undefined) renderStep(mapped)
      else activateDoor(door)
    })
  })

  stage.addEventListener("click", (event) => {
    const taskCheck = event.target.closest("[data-toggle-task]")
    if (taskCheck) {
      toggleRow(taskCheck, true)
      return
    }
    const guestCheck = event.target.closest("[data-toggle-guest-task]")
    if (guestCheck) {
      toggleRow(guestCheck, false)
      return
    }
    const assigneeBtn = event.target.closest("[data-cycle-assignee]")
    if (assigneeBtn) {
      cycleAssignee(assigneeBtn)
    }
  })

  if (addForm && newTaskInput && taskList) {
    addForm.addEventListener("submit", (event) => {
      event.preventDefault()
      const title = newTaskInput.value.trim()
      if (!title) return

      const li = document.createElement("li")
      li.className = "pm-task-row"
      li.dataset.taskItem = ""

      const check = document.createElement("button")
      check.type = "button"
      check.className = "pm-check"
      check.setAttribute("role", "checkbox")
      check.setAttribute("aria-checked", "false")
      check.setAttribute("aria-label", `Toggle task: ${title}`)
      check.dataset.toggleTask = ""
      const box = document.createElement("span")
      box.className = "pm-check-box"
      box.setAttribute("aria-hidden", "true")
      check.appendChild(box)

      const text = document.createElement("span")
      text.className = "pm-task-title"
      text.textContent = title

      const assignee = document.createElement("button")
      assignee.type = "button"
      assignee.className = "pm-assignee"
      assignee.title = "Click to reassign"
      assignee.dataset.cycleAssignee = ""
      assignee.dataset.assigneeIndex = "0"
      assignee.textContent = ASSIGNEES[0].label

      li.append(check, text, assignee)
      taskList.appendChild(li)
      newTaskInput.value = ""
      updateProgress()
    })
  }

  if (approveButton && approvalStatus) {
    approveButton.addEventListener("click", () => {
      approved = !approved
      approveButton.classList.toggle("is-approved", approved)
      approveButton.textContent = approved ? "Approved" : "Approve"
      approvalStatus.textContent = approved ? "Decision logged for the studio" : "Ready for your review"
    })
  }

  updateProgress()
  renderStep(0)
})()
