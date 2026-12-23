import { expect, test } from "bun:test"
import { confirmWithDialog } from "../../app/javascript/confirm_dialog"

// The module drives the shell <dialog> through the platform's method="dialog"
// contract, so the fake only needs showModal, the close event, and returnValue.
async function withFakeDialog(run) {
  const originalDocument = globalThis.document
  const listeners = {}
  const title = { textContent: "" }
  const message = { textContent: "" }
  const confirmButton = { textContent: "", dataset: {} }
  const dialog = {
    dataset: { confirmLabel: "Confirm" },
    returnValue: "stale-from-last-time",
    open: false,
    querySelector: (selector) => (selector === "button[value='confirm']" ? confirmButton : null),
    showModal() { this.open = true },
    addEventListener(type, listener) { listeners[type] = listener },
    closeWith(value) {
      this.open = false
      this.returnValue = value
      listeners.close()
    },
  }
  globalThis.document = {
    getElementById: (id) => ({ "turbo-confirm": dialog, "turbo-confirm-title": title, "turbo-confirm-message": message })[id],
  }

  try {
    return await run({ dialog, title, message, confirmButton })
  } finally {
    if (originalDocument === undefined) {
      delete globalThis.document
    } else {
      globalThis.document = originalDocument
    }
  }
}

test("shows the message, repeats the submitter's verb, and resolves true on confirm", async () => {
  await withFakeDialog(async ({ dialog, title, message, confirmButton }) => {
    const submitter = { value: "", textContent: "  Revoke  " }
    const answer = confirmWithDialog("Revoke helper? It stops working.", null, submitter)

    expect(dialog.open).toBe(true)
    expect(title.textContent).toBe("Revoke")
    expect(message.textContent).toBe("Revoke helper? It stops working.")
    expect(confirmButton.textContent).toBe("Revoke")

    dialog.closeWith("confirm")
    expect(await answer).toBe(true)
  })
})

test("cancel and Escape resolve false, including a stale returnValue from an earlier confirm", async () => {
  await withFakeDialog(async ({ dialog }) => {
    const cancelled = confirmWithDialog("Sure?", null, null)
    dialog.closeWith("cancel")
    expect(await cancelled).toBe(false)

    // Escape closes without a submitter: returnValue stays as reset ("").
    const escaped = confirmWithDialog("Sure?", null, null)
    expect(dialog.returnValue).toBe("")
    dialog.closeWith(dialog.returnValue)
    expect(await escaped).toBe(false)
  })
})

test("an input submitter carries its label through value; no submitter uses the translated dialog label", async () => {
  await withFakeDialog(async ({ dialog, confirmButton }) => {
    const viaInput = confirmWithDialog("Take over?", null, { value: "Take over", textContent: "" })
    expect(confirmButton.textContent).toBe("Take over")
    dialog.closeWith("cancel")
    await viaInput

    dialog.dataset.confirmLabel = "Confirmer"
    const bare = confirmWithDialog("Sure?", null, null)
    expect(confirmButton.textContent).toBe("Confirmer")
    dialog.closeWith("cancel")
    await bare
  })
})

test("applies primary or warning dialog tone from data-turbo-confirm-tone and defaults to error", async () => {
  await withFakeDialog(async ({ dialog }) => {
    const primary = confirmWithDialog("Retry task?", { dataset: { turboConfirmTone: "primary" } }, { value: "Retry", textContent: "" })
    expect(dialog.dataset.tone).toBe("primary")
    dialog.closeWith("cancel")
    await primary

    const warning = confirmWithDialog("Archive?", null, { value: "", textContent: "Archive", dataset: { turboConfirmTone: "warning" } })
    expect(dialog.dataset.tone).toBe("warning")
    dialog.closeWith("cancel")
    await warning

    const destructive = confirmWithDialog("Stop?", null, { value: "", textContent: "Stop" })
    expect(dialog.dataset.tone).toBe("error")
    dialog.closeWith("cancel")
    await destructive
  })
})
