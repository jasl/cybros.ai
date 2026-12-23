import { botsPage, PANEL } from "./page.js";

// Scoped Peers (Bots) remain directly addressable at `/panels/bots` and
// embedded inside the unified Channels & Peers hub.
export function register(ui, shell) {
  ui.slots.register("main", { key: PANEL }, () => botsPage(shell));
}
