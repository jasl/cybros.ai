import type { ShellBridge } from "../types";

export async function openPersonalDesk(shell: ShellBridge): Promise<void> {
  try {
    const ws = shell.workspaces.current();
    const res = await shell.call<{
      conversation: { public_id: string; workspace_public_id: string };
    }>("/personal_desk", {
      method: "POST",
      body: ws ? { workspace_public_id: ws } : {},
    });
    shell.conversations.select(res.conversation.public_id, {
      workspace: res.conversation.workspace_public_id,
    });
    shell.navigate("conversation");
  } catch (err) {
    const message = err instanceof Error ? err.message : "Could not open Personal Desk";
    shell.toast(message, { tone: "error" });
  }
}

export function openKnowledgeTab(shell: ShellBridge, tab: "memory" | "skills"): void {
  shell.router.push({ panel: "knowledge", item: tab, conversation: null, workspace: null }, { notify: true });
  shell.navigation.set?.("knowledge");
}

export function openChannelsTab(shell: ShellBridge, tab: "sources" | "telegram" | "peers"): void {
  shell.router.push({ panel: "channels", item: tab, conversation: null, workspace: null }, { notify: true });
  shell.navigation.set?.("channels");
}
