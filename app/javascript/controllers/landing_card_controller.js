import { Controller } from "@hotwired/stimulus"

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

export default class extends Controller {
  static targets = [
    "doorTab", "panel", "taskList", "taskItem", "progress",
    "newTaskInput", "approveButton", "approvalStatus",
    "guideCounter", "guideTitle", "guideCopy", "guideNext", "spotlight"
  ]

  connect() {
    this.approved = false
    this.stepIndex = 0
    this.updateProgress()
    this.renderStep(0)
  }

  prevStep() {
    const next = (this.stepIndex - 1 + GUIDE_STEPS.length) % GUIDE_STEPS.length
    this.renderStep(next)
  }

  nextStep() {
    const next = (this.stepIndex + 1) % GUIDE_STEPS.length
    this.renderStep(next)
  }

  switchDoor(event) {
    const door = event.currentTarget.dataset.door
    const mappedStep = DOOR_TO_STEP[door]
    if (mappedStep !== undefined) {
      this.renderStep(mappedStep)
    } else {
      this.activateDoor(door)
    }
  }

  toggleTask(event) {
    const button = event.currentTarget
    const row = button.closest(".pm-task-row")
    const done = button.getAttribute("aria-checked") !== "true"
    button.setAttribute("aria-checked", done ? "true" : "false")
    row.classList.toggle("is-done", done)
    this.updateProgress()
  }

  toggleGuestTask(event) {
    const button = event.currentTarget
    const row = button.closest(".pm-task-row")
    const done = button.getAttribute("aria-checked") !== "true"
    button.setAttribute("aria-checked", done ? "true" : "false")
    row.classList.toggle("is-done", done)
  }

  cycleAssignee(event) {
    const button = event.currentTarget
    const nextIndex = (Number(button.dataset.assigneeIndex || 0) + 1) % ASSIGNEES.length
    const next = ASSIGNEES[nextIndex]
    button.dataset.assigneeIndex = String(nextIndex)
    button.textContent = next.label
    button.classList.remove("is-freelancer", "is-client")
    if (next.tone) button.classList.add(next.tone)
  }

  addTask(event) {
    event.preventDefault()
    const title = this.newTaskInputTarget.value.trim()
    if (!title) return

    const li = document.createElement("li")
    li.className = "pm-task-row"
    li.dataset.landingCardTarget = "taskItem"

    const check = document.createElement("button")
    check.type = "button"
    check.className = "pm-check"
    check.setAttribute("role", "checkbox")
    check.setAttribute("aria-checked", "false")
    check.setAttribute("aria-label", `Toggle task: ${title}`)
    check.dataset.action = "landing-card#toggleTask"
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
    assignee.dataset.action = "landing-card#cycleAssignee"
    assignee.dataset.assigneeIndex = "0"
    assignee.textContent = ASSIGNEES[0].label

    li.append(check, text, assignee)
    this.taskListTarget.appendChild(li)
    this.newTaskInputTarget.value = ""
    this.updateProgress()
  }

  toggleApproval() {
    this.approved = !this.approved
    this.approveButtonTarget.classList.toggle("is-approved", this.approved)
    this.approveButtonTarget.textContent = this.approved ? "Approved" : "Approve"
    this.approvalStatusTarget.textContent = this.approved ? "Decision logged for the studio" : "Ready for your review"
  }

  renderStep(index) {
    this.stepIndex = index
    const step = GUIDE_STEPS[index]
    this.activateDoor(step.door)

    if (this.hasGuideCounterTarget) {
      this.guideCounterTarget.textContent = `${index + 1} / ${GUIDE_STEPS.length}`
    }
    if (this.hasGuideTitleTarget) {
      this.guideTitleTarget.textContent = step.title
    }
    if (this.hasGuideCopyTarget) {
      this.guideCopyTarget.innerHTML = step.html
    }
    if (this.hasGuideNextTarget) {
      this.guideNextTarget.textContent = index === GUIDE_STEPS.length - 1 ? "Replay" : "Next"
    }

    this.spotlightTargets.forEach((zone) => {
      zone.classList.toggle("is-spotlight", Number(zone.dataset.spotlightStep) === index)
    })
  }

  activateDoor(door) {
    this.doorTabTargets.forEach((tab) => {
      const active = tab.dataset.door === door
      tab.classList.toggle("is-active", active)
      tab.setAttribute("aria-selected", active ? "true" : "false")
    })
    this.panelTargets.forEach((panel) => {
      const active = panel.dataset.door === door
      panel.classList.toggle("is-active", active)
      panel.setAttribute("aria-hidden", active ? "false" : "true")
      panel.inert = !active
    })
  }

  updateProgress() {
    const total = this.taskItemTargets.length
    const done = this.taskItemTargets.filter((row) => row.classList.contains("is-done")).length
    this.progressTarget.textContent = `${done} / ${total} done`
  }
}
