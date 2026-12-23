// Replaces Turbo's native window.confirm for every data-turbo-confirm
// submission (wired in application.js). The shell <dialog>
// (layouts/shared/_confirm_dialog) closes through method="dialog" buttons,
// so the chosen branch arrives as returnValue: "confirm" resolves true and
// anything else — Cancel, Escape, the backdrop — resolves false.
export function confirmWithDialog(message, form, submitter) {
  const dialog = document.getElementById("turbo-confirm")
  document.getElementById("turbo-confirm-message").textContent = message
  const confirmButton = dialog.querySelector("button[value='confirm']")
  const label = submitterLabel(submitter, dialog.dataset.confirmLabel)
  document.getElementById("turbo-confirm-title").textContent = label
  confirmButton.textContent = label
  const tone = submitter?.dataset?.turboConfirmTone || form?.dataset?.turboConfirmTone || "error"
  dialog.dataset.tone = ["primary", "warning"].includes(tone) ? tone : "error"

  dialog.returnValue = ""
  dialog.showModal()
  return new Promise((resolve) => {
    dialog.addEventListener("close", () => resolve(dialog.returnValue === "confirm"), { once: true })
  })
}

// The confirm branch repeats the verb the user just pressed: button_to
// renders a <button> (textContent), form.submit an <input> (value).
function submitterLabel(submitter, fallback) {
  const label = submitter && (submitter.value || submitter.textContent).trim()
  return label || fallback
}
