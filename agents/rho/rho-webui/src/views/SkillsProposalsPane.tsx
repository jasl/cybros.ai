import { Check, Edit3, Sparkles, Trash2, Wrench, X } from "lucide-react";
import { Modal } from "../components/Modal";
import { SimpleMarkdown } from "../components/SimpleMarkdown";
import type { SkillDraft } from "../types";

export interface InstalledSkillRow {
  public_id: string;
  name: string;
  scope: "agent" | "workspace";
  description?: string;
  collection_public_id: string;
  lock_version: number;
}

export interface SkillsApiPayload {
  collections?: Record<string, { public_id: string }>;
  agent?: InstalledSkillRow[];
  workspace?: InstalledSkillRow[];
  project?: Array<{ name: string; description?: string }>;
}

interface SkillsProposalsPaneProps {
  drafts: SkillDraft[];
  allInstalledSkills: InstalledSkillRow[];
  projectSkills: Array<{ name: string; description?: string }>;
  selectedSkill: { scope: "agent" | "workspace"; name: string } | null;
  skillBody: string;
  saving: boolean;
  onInspectSkill: (scope: "agent" | "workspace", name: string) => void;
  onApproveDraft: (draft: SkillDraft) => void;
  onDismissDraft: (draft: SkillDraft) => void;
  onEditSkill: (row: InstalledSkillRow) => void;
  onRemoveSkill: (row: InstalledSkillRow) => void;
}

export function SkillsProposalsPane({
  drafts,
  allInstalledSkills,
  projectSkills,
  selectedSkill,
  skillBody,
  saving,
  onInspectSkill,
  onApproveDraft,
  onDismissDraft,
  onEditSkill,
  onRemoveSkill,
}: SkillsProposalsPaneProps) {
  const activeRow = selectedSkill
    ? allInstalledSkills.find(
        (r) => r.scope === selectedSkill.scope && r.name === selectedSkill.name,
      )
    : undefined;

  return (
    <div className="flex min-h-0 flex-1 flex-col overflow-y-auto">
      {drafts.length > 0 ? (
        <div className="border-b border-line bg-warn-soft/25 px-6 py-4">
          <div className="mb-3 flex items-center gap-2 text-xs font-semibold uppercase tracking-wider text-warn-ink">
            <Sparkles className="h-4 w-4" />
            <span>Proposed skill drafts awaiting review ({drafts.length})</span>
          </div>
          <div className="grid grid-cols-1 gap-3 xl:grid-cols-2">
            {drafts.map((draft) => (
              <div key={draft.public_id} className="sa-card p-4">
                <div className="flex items-start justify-between gap-3">
                  <div>
                    <div className="flex items-center gap-2">
                      <span className="font-mono text-sm font-semibold text-ink">/{draft.name}</span>
                      <span className="rounded-full bg-module px-2 py-0.5 text-[11px] font-medium text-ink-2">
                        {draft.scope === "agent" ? "Personal" : "Workspace"}
                      </span>
                    </div>
                    <p className="mt-1 text-xs text-ink-2">{draft.description}</p>
                  </div>
                  <div className="flex shrink-0 items-center gap-1.5">
                    <button
                      type="button"
                      disabled={saving}
                      onClick={() => onApproveDraft(draft)}
                      className="inline-flex items-center gap-1 rounded-lg bg-brand px-3 py-1.5 text-xs font-medium text-brand-ink hover:opacity-90"
                    >
                      <Check className="h-3.5 w-3.5" /> Approve
                    </button>
                    <button
                      type="button"
                      disabled={saving}
                      onClick={() => onDismissDraft(draft)}
                      className="inline-flex items-center gap-1 rounded-lg border border-line bg-surface px-2.5 py-1.5 text-xs font-medium text-ink hover:bg-hover"
                    >
                      <X className="h-3.5 w-3.5" /> Dismiss
                    </button>
                  </div>
                </div>
                <details className="mt-3 rounded-xl border border-line bg-module/50 px-3 py-2">
                  <summary className="cursor-pointer text-xs font-medium text-ink-2">
                    Inspect skill instructions
                  </summary>
                  <div className="mt-2 border-t border-line pt-2">
                    <SimpleMarkdown text={draft.content} />
                  </div>
                </details>
              </div>
            ))}
          </div>
        </div>
      ) : null}

      <div className="grid min-h-0 flex-1 grid-cols-1 lg:grid-cols-[310px_minmax(0,1fr)]">
        <aside className="space-y-3 border-b border-line p-4 lg:border-r lg:border-b-0">
          <div className="px-1 text-[11px] font-semibold uppercase tracking-wider text-ink-3">
            Published Skills ({allInstalledSkills.length})
          </div>
          {allInstalledSkills.length === 0 ? (
            <div className="py-8 text-center text-xs text-ink-3">
              No published skills yet. Ask rho to draft a reusable workflow with `propose_skill`, or author one above.
            </div>
          ) : (
            <div className="space-y-1">
              {allInstalledSkills.map((row) => {
                const active = selectedSkill?.name === row.name && selectedSkill?.scope === row.scope;
                return (
                  <button
                    key={`${row.scope}-${row.name}`}
                    type="button"
                    onClick={() => onInspectSkill(row.scope, row.name)}
                    className={`flex w-full flex-col gap-0.5 rounded-xl border p-2.5 text-left transition-colors ${
                      active ? "border-brand bg-brand-soft/40" : "border-transparent hover:bg-nav-hover"
                    }`}
                  >
                    <div className="flex items-center justify-between gap-2">
                      <span className="font-mono text-xs font-semibold text-ink">/{row.name}</span>
                      <span className="rounded-full bg-module px-2 py-0.2 text-[10px] text-ink-3">
                        {row.scope}
                      </span>
                    </div>
                    {row.description ? (
                      <span className="line-clamp-2 text-[11.5px] text-ink-2">{row.description}</span>
                    ) : null}
                  </button>
                );
              })}
            </div>
          )}

          {projectSkills.length > 0 ? (
            <div className="border-t border-line pt-3">
              <div className="mb-1.5 px-1 text-[11px] font-semibold uppercase tracking-wider text-ink-3">
                Environment Checkout Skills
              </div>
              {projectSkills.map((p) => (
                <div key={p.name} className="rounded-lg px-2 py-1.5 text-xs">
                  <div className="font-mono font-medium text-ink">/{p.name}</div>
                  {p.description ? <div className="text-[11px] text-ink-3">{p.description}</div> : null}
                </div>
              ))}
            </div>
          ) : null}
        </aside>

        <section className="flex min-h-0 flex-col p-6">
          {!selectedSkill ? (
            <div className="flex flex-1 flex-col items-center justify-center text-center text-ink-3">
              <Wrench className="mb-2 h-8 w-8 opacity-45" />
              <div className="text-sm font-medium text-ink-2">Select a skill to read its playbook</div>
            </div>
          ) : (
            <div className="mx-auto w-full max-w-3xl">
              <div className="sa-card p-6">
                <div className="flex flex-wrap items-start justify-between gap-3 border-b border-line pb-4">
                  <div>
                    <div className="flex items-center gap-2">
                      <h2 className="font-mono text-base font-semibold text-ink">/{selectedSkill.name}</h2>
                      <span className="rounded-full bg-module px-2.5 py-0.5 text-xs text-ink-2">
                        {selectedSkill.scope === "agent" ? "Personal skill" : "Workspace skill"}
                      </span>
                    </div>
                    {activeRow?.description ? (
                      <p className="mt-1 text-xs text-ink-2">{activeRow.description}</p>
                    ) : null}
                  </div>
                  {activeRow ? (
                    <div className="flex items-center gap-2">
                      <button
                        type="button"
                        onClick={() => onEditSkill(activeRow)}
                        className="inline-flex items-center gap-1 rounded-lg border border-line px-2.5 py-1 text-xs font-medium text-ink hover:bg-hover"
                      >
                        <Edit3 className="h-3.5 w-3.5" /> Edit
                      </button>
                      <button
                        type="button"
                        onClick={() => onRemoveSkill(activeRow)}
                        className="rounded-lg p-1.5 text-ink-3 hover:bg-danger-soft hover:text-danger"
                      >
                        <Trash2 className="h-3.5 w-3.5" />
                      </button>
                    </div>
                  ) : null}
                </div>
                <div className="pt-4">
                  <SimpleMarkdown text={skillBody} />
                </div>
              </div>
            </div>
          )}
        </section>
      </div>
    </div>
  );
}

export function AuthorSkillModal({
  open,
  saving,
  scope,
  name,
  description,
  content,
  onChangeScope,
  onChangeName,
  onChangeDescription,
  onChangeContent,
  onClose,
  onSubmit,
}: {
  open: boolean;
  saving: boolean;
  scope: "agent" | "workspace";
  name: string;
  description: string;
  content: string;
  onChangeScope: (scope: "agent" | "workspace") => void;
  onChangeName: (name: string) => void;
  onChangeDescription: (desc: string) => void;
  onChangeContent: (content: string) => void;
  onClose: () => void;
  onSubmit: () => void;
}) {
  return (
    <Modal
      open={open}
      onClose={onClose}
      title="Author or update skill"
      description="Publish reusable instructions into your Personal (agent) or Workspace skill catalog."
    >
      <form
        className="space-y-3.5"
        onSubmit={(e) => {
          e.preventDefault();
          onSubmit();
        }}
      >
        <div className="grid grid-cols-2 gap-3">
          <div>
            <label className="block text-xs font-medium text-ink mb-1">Scope</label>
            <select
              value={scope}
              onChange={(e) => onChangeScope(e.target.value as "agent" | "workspace")}
              className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink"
            >
              <option value="agent">Personal (agent)</option>
              <option value="workspace">Shared (workspace)</option>
            </select>
          </div>
          <div>
            <label className="block text-xs font-medium text-ink mb-1">Skill slug</label>
            <input
              type="text"
              required
              value={name}
              onChange={(e) => onChangeName(e.target.value)}
              placeholder="weekly-brief"
              className="w-full rounded-lg border border-line bg-surface px-3 py-2 font-mono text-xs text-ink"
            />
          </div>
        </div>
        <div>
          <label className="block text-xs font-medium text-ink mb-1">Short catalog description</label>
          <input
            type="text"
            required
            value={description}
            onChange={(e) => onChangeDescription(e.target.value)}
            placeholder="When rho should load and follow this skill"
            className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink"
          />
        </div>
        <div>
          <label className="block text-xs font-medium text-ink mb-1">Markdown instructions</label>
          <textarea
            rows={8}
            required
            value={content}
            onChange={(e) => onChangeContent(e.target.value)}
            className="w-full rounded-lg border border-line bg-surface p-3 font-mono text-xs text-ink"
          />
        </div>
        <div className="flex justify-end gap-2 border-t border-line pt-3">
          <button
            type="button"
            onClick={onClose}
            className="rounded-lg border border-line px-3.5 py-1.5 text-xs font-medium text-ink"
          >
            Cancel
          </button>
          <button
            type="submit"
            disabled={saving}
            className="rounded-lg bg-brand px-4 py-1.5 text-xs font-medium text-brand-ink"
          >
            Publish skill
          </button>
        </div>
      </form>
    </Modal>
  );
}
