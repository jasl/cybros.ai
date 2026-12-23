import { t } from "../../kernel/i18n.js";
import { nexusPage } from "./page.js";

// Nexus account administration remains addressable at `/panels/nexus` and
// consolidated under Settings so the primary sidebar stays calm.
export function register(ui, shell) {
  ui.slots.register("main", { key: "nexus" }, () => nexusPage(shell));
  ui.slots.register("settings.section", { key: "nexus", order: 28, label: () => t("brand.nexus") },
    () => nexusPage(shell));
}
