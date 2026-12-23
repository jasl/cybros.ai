import { type ReactNode, useEffect, useRef } from "react";
import { createRoot, type Root } from "react-dom/client";
import type { SlotComponent } from "../types";

interface SlotHostProps {
  factory: (props: Record<string, unknown>) => SlotComponent;
  slotProps?: Record<string, unknown>;
  className?: string;
}

/**
 * Hosts a plain DOM `{ element, update?, dispose? }` view contributed by a
 * dynamic rho extension (e.g. `rho-ingress-telegram` or `Bots`) inside React.
 */
export function SlotHost({ factory, slotProps = {}, className = "" }: SlotHostProps) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const instanceRef = useRef<SlotComponent | null>(null);

  useEffect(() => {
    const container = containerRef.current;
    if (!container) return undefined;
    const instance = factory(slotProps);
    instanceRef.current = instance;
    container.replaceChildren(instance.element);
    return () => {
      instance.dispose?.();
      instanceRef.current = null;
      container.replaceChildren();
    };
  }, [factory]);

  useEffect(() => {
    instanceRef.current?.update?.(slotProps);
  }, [slotProps]);

  return <div ref={containerRef} className={className} />;
}

/**
 * Wraps a React 19 view into `rho-webui`'s keyed slot contract
 * (`(props) => { element, update, dispose }`).
 */
export function mountReactView<P extends Record<string, unknown>>(
  render: (props: P) => ReactNode,
  rootClassName = "sa-workbench",
): (initialProps: P) => SlotComponent {
  return (initialProps: P) => {
    const host = document.createElement("div");
    host.className = rootClassName;
    let currentProps = initialProps;
    let root: Root | null = createRoot(host);
    root.render(render(currentProps));

    return {
      element: host,
      update(nextProps: Record<string, unknown>) {
        currentProps = { ...currentProps, ...(nextProps as Partial<P>) };
        root?.render(render(currentProps));
      },
      dispose() {
        const mounted = root;
        root = null;
        if (typeof window !== "undefined") mounted?.unmount();
        host.remove();
      },
    };
  };
}
