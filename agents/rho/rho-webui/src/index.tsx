import { createRoot } from "react-dom/client";
import { openPersonalDesk } from "./bridge/actions";
import { mountReactView } from "./bridge/SlotHost";
import { CommandPalette } from "./components/CommandPalette";
import { HeroQuickStart } from "./components/HeroQuickStart";
import { SuperagentSidebarNav } from "./components/SuperagentSidebarNav";
import type { QuestionForm, ShellBridge, SlotComponent } from "./types";
import { ChannelsPeersWorkbench } from "./views/ChannelsPeersWorkbench";
import { InboxWorkbench } from "./views/InboxWorkbench";
import { KnowledgeWorkbench } from "./views/KnowledgeWorkbench";
import { RoutinesWorkbench } from "./views/RoutinesWorkbench";

export { openPersonalDesk };

interface UiHandle {
  slots: {
    register: (
      slotName: string,
      options: Record<string, unknown>,
      factory: (props: Record<string, unknown>) => SlotComponent,
    ) => () => void;
  };
}

export function registerSuperagentWorkbenches(
  ui: UiHandle,
  shell: ShellBridge,
  options: { questionForm: QuestionForm; botsPageFactory: (props: Record<string, unknown>) => SlotComponent },
): void {
  // 1. Primary 4-item Superagent Navigation in Sidebar
  ui.slots.register(
    "sidebar.panellist",
    { id: "superagent-primary", order: 0 },
    mountReactView<{ current?: string; collapsed?: boolean }>(
      (props) => (
        <SuperagentSidebarNav
          shell={shell}
          current={String(props.current || "conversation")}
          collapsed={Boolean(props.collapsed)}
        />
      ),
      "sa-sidebar-nav",
    ),
  );

  // 2. Main Workbenches
  ui.slots.register(
    "main",
    { key: "inbox" },
    mountReactView<{ visible?: boolean }>((props) => (
      <InboxWorkbench shell={shell} questionForm={options.questionForm} visible={props.visible ?? true} />
    )),
  );

  ui.slots.register(
    "main",
    { key: "routines" },
    mountReactView<{ visible?: boolean }>((props) => (
      <RoutinesWorkbench shell={shell} visible={props.visible ?? true} />
    )),
  );

  ui.slots.register(
    "main",
    { key: "knowledge" },
    mountReactView<{ visible?: boolean }>((props) => (
      <KnowledgeWorkbench shell={shell} visible={props.visible ?? true} />
    )),
  );

  ui.slots.register(
    "main",
    { key: "memory" },
    mountReactView<{ visible?: boolean }>((props) => (
      <KnowledgeWorkbench shell={shell} initialMode="memory" visible={props.visible ?? true} />
    )),
  );

  ui.slots.register(
    "main",
    { key: "skills" },
    mountReactView<{ visible?: boolean }>((props) => (
      <KnowledgeWorkbench shell={shell} initialMode="skills" visible={props.visible ?? true} />
    )),
  );

  ui.slots.register(
    "main",
    { key: "channels" },
    mountReactView<{ visible?: boolean }>((props) => (
      <ChannelsPeersWorkbench
        shell={shell}
        botsPageFactory={options.botsPageFactory}
        visible={props.visible ?? true}
      />
    )),
  );

  // 3. Global Cmd+K / Ctrl+K Command Palette
  const paletteHost = document.createElement("div");
  document.body.append(paletteHost);
  const paletteRoot = createRoot(paletteHost);
  paletteRoot.render(<CommandPalette shell={shell} />);
  shell.signal.addEventListener(
    "abort",
    () => {
      if (typeof window !== "undefined") paletteRoot.unmount();
      paletteHost.remove();
    },
    { once: true },
  );
}

export function mountHeroQuickStart(
  shell: ShellBridge,
  onPrefill: (prompt: string) => void,
): SlotComponent {
  return mountReactView(
    () => <HeroQuickStart shell={shell} onPrefill={onPrefill} />,
    "sa-hero-quickstart",
  )({});
}

export function triggerCommandPalette(): void {
  window.dispatchEvent(new CustomEvent("rho:open-command-palette"));
}
