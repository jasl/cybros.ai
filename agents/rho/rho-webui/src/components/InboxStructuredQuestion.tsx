import { useCallback, useRef } from "react";
import { SlotHost } from "../bridge/SlotHost";
import type { HeldAsk, QuestionForm } from "../types";

export function InboxStructuredQuestion({ ask, questionForm, disabled, onRespond }: {
  ask: HeldAsk;
  questionForm: QuestionForm;
  disabled: boolean;
  onRespond: (ask: HeldAsk, decision: "answer", body: { answer: Record<string, unknown> }) => Promise<boolean>;
}) {
  const draft = useRef<Record<string, unknown>>({});
  const mount = useCallback(() => questionForm(ask, {
    writable: !disabled,
    draft: draft.current,
    respond: (body) => onRespond(ask, "answer", body),
  }), [ask, questionForm, disabled, onRespond]);

  return <SlotHost factory={mount} />;
}
