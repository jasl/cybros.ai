import { t } from "../../kernel/i18n.js";
import { pluginsPage } from "./page.js";
import { createSwitching } from "./switching.js";

// Plugins remain addressable at `/plugins` and `/plugins/<id>` and live
// inside Settings as a consolidated system section.
export function register(ui, shell) {
  const switching = createSwitching(shell);
  ui.slots.register("main", { key: "plugins" }, () => pluginsPage(shell, switching));
  ui.slots.register("settings.section", { key: "plugins", order: 25, label: () => t("common.plugins") },
    () => pluginsPage(shell, switching));
}
