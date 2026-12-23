import { expect, test } from "bun:test"
import LocalTimeController from "../../app/javascript/controllers/ui/local_time_controller"

test("formats a valid ISO-8601 datetime in the document locale and preserves UTC title", () => {
  const originalDocument = globalThis.document
  globalThis.document = { documentElement: { lang: "en" } }
  const attributes = { datetime: "2026-11-24T07:33:00Z" }
  const element = {
    textContent: "2026-11-24 07:33:00 UTC",
    getAttribute: (name) => attributes[name] ?? null,
    setAttribute: (name, value) => { attributes[name] = value },
  }
  const controller = Object.create(LocalTimeController.prototype)
  Object.defineProperty(controller, "element", { value: element })

  try {
    controller.connect()
    expect(attributes.title).toBe("2026-11-24T07:33:00.000Z")
    expect(element.textContent).toContain("2026")
    expect(element.textContent).not.toBe("2026-11-24 07:33:00 UTC")
  } finally {
    if (originalDocument === undefined) delete globalThis.document
    else globalThis.document = originalDocument
  }
})
