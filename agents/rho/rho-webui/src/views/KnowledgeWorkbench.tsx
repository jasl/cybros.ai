import {
  BookOpen,
  Edit3,
  Eye,
  FileText,
  Folder,
  Plus,
  RefreshCw,
  Search,
  Sparkles,
  Trash2,
  Wrench,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useState } from "react";
import { notifySuperagentChanged, useObservable } from "../bridge/hooks";
import { Modal } from "../components/Modal";
import { SimpleMarkdown } from "../components/SimpleMarkdown";
import type {
  MemoryDocument,
  MemoryIndexEntry,
  ShellBridge,
  SkillDraft,
} from "../types";
import {
  AuthorSkillModal,
  type InstalledSkillRow,
  type SkillsApiPayload,
  SkillsProposalsPane,
} from "./SkillsProposalsPane";

type KnowledgeMode = "memory" | "skills";
type MemoryScopeFilter = "all" | "speaker" | "agent" | "workspace";

export function KnowledgeWorkbench({
  shell,
  initialMode,
  visible = true,
}: {
  shell: ShellBridge;
  initialMode?: KnowledgeMode;
  visible?: boolean;
}) {
  const wsState = useObservable(shell.workspaces.state);
  const workspaceId = wsState.current;

  const [mode, setMode] = useState<KnowledgeMode>(() => {
    if (initialMode) return initialMode;
    const addrItem = shell.router.read().item;
    return addrItem === "skills" ? "skills" : "memory";
  });

  useEffect(() => {
    const stop = shell.router.subscribe((addr) => {
      if (addr.panel === "knowledge") {
        if (addr.item === "skills") setMode("skills");
        else if (addr.item === "memory") setMode("memory");
      }
    });
    return stop;
  }, [shell]);

  const [error, setError] = useState("");
  const [deskId, setDeskId] = useState<string | null>(null);

  // Memory State
  const [memoryEntries, setMemoryEntries] = useState<MemoryIndexEntry[]>([]);
  const [scopeFilter, setScopeFilter] = useState<MemoryScopeFilter>("all");
  const [searchQuery, setSearchQuery] = useState("");
  const [selectedPath, setSelectedPath] = useState<string | null>(null);
  const [currentDoc, setCurrentDoc] = useState<MemoryDocument | null>(null);
  const [docContentDraft, setDocContentDraft] = useState("");
  const [editingDoc, setEditingDoc] = useState(false);
  const [newPageOpen, setNewPageOpen] = useState(false);
  const [newPagePath, setNewPagePath] = useState("speaker/");

  // Soul Modal State
  const [soulOpen, setSoulOpen] = useState(false);
  const [soulText, setSoulText] = useState("");
  const [soulAvailable, setSoulAvailable] = useState(true);

  // Skills State
  const [drafts, setDrafts] = useState<SkillDraft[]>([]);
  const [skillsPayload, setSkillsPayload] = useState<SkillsApiPayload>({});
  const [selectedSkill, setSelectedSkill] = useState<{ scope: "agent" | "workspace"; name: string } | null>(null);
  const [skillBody, setSkillBody] = useState("");
  const [authorOpen, setAuthorOpen] = useState(false);
  const [authorScope, setAuthorScope] = useState<"agent" | "workspace">("agent");
  const [authorName, setAuthorName] = useState("");
  const [authorDesc, setAuthorDesc] = useState("");
  const [authorContent, setAuthorContent] = useState("");
  const [saving, setSaving] = useState(false);

  const openMemoryDocument = useCallback(
    async (path: string, resolvedDeskId?: string | null) => {
      const targetDesk = resolvedDeskId ?? deskId;
      if (!targetDesk || !workspaceId || !path) return;
      setSelectedPath(path);
      setEditingDoc(false);
      try {
        const res = await shell.call<{ memory: MemoryDocument }>("/conversations/memory/read", {
          method: "POST",
          body: { public_id: targetDesk, workspace_public_id: workspaceId, path },
        });
        setCurrentDoc(res.memory);
        setDocContentDraft(res.memory.content || "");
      } catch {
        setCurrentDoc(null);
        setDocContentDraft("");
      }
    },
    [deskId, shell, workspaceId],
  );

  const refresh = useCallback(async () => {
    if (!workspaceId) return;
    try {
      const deskRes = await shell.call<{ conversation: { public_id: string } }>("/personal_desk", {
        method: "POST",
        body: { workspace_public_id: workspaceId },
      });
      const resolvedDesk = deskRes.conversation.public_id;
      setDeskId(resolvedDesk);

      const [memRes, skillsRes, draftsRes] = await Promise.all([
        shell.call<{ memory?: MemoryIndexEntry[] }>(
          `/conversations/memory?public_id=${encodeURIComponent(resolvedDesk)}&workspace_public_id=${encodeURIComponent(workspaceId)}`,
        ),
        shell.call<{ skills?: SkillsApiPayload }>("/skills"),
        shell.call<{ skill_drafts?: SkillDraft[] }>("/skills/drafts"),
      ]);

      const rows = memRes.memory || [];
      setMemoryEntries(rows);
      setSkillsPayload(skillsRes.skills || {});
      const pendingDrafts = draftsRes.skill_drafts || [];
      setDrafts(pendingDrafts.filter((draft) => draft.scope === "agent" || draft.workspace_public_id === workspaceId));
      setError("");
      notifySuperagentChanged();

      if (rows.length > 0 && (!selectedPath || !rows.some((r) => r.path === selectedPath))) {
        openMemoryDocument(rows[0].path, resolvedDesk);
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load Knowledge workspace");
    }
  }, [openMemoryDocument, selectedPath, shell, workspaceId]);

  useEffect(() => {
    if (visible) refresh();
  }, [refresh, visible]);

  const loadSoul = async () => {
    setSoulOpen(true);
    try {
      const res = await shell.call<{ status: number; body?: { prompt_document?: { content?: string } } }>(
        "/nexus/request",
        { method: "POST", body: { method: "GET", path: "/api/v1/persona" } },
      );
      if (res.status === 200) {
        setSoulAvailable(true);
        setSoulText(res.body?.prompt_document?.content || "");
      } else if (res.status === 404) {
        setSoulAvailable(true);
        setSoulText("");
      } else {
        setSoulAvailable(false);
      }
    } catch {
      setSoulAvailable(false);
    }
  };

  const saveSoul = async () => {
    setSaving(true);
    try {
      const res = await shell.call<{ status: number; body?: { error?: { message?: string } } }>(
        "/nexus/request",
        {
          method: "POST",
          body: { method: "PUT", path: "/api/v1/persona", body: { prompt_document: { content: soulText } } },
        },
      );
      if (res.status >= 400) throw new Error(res.body?.error?.message || "Could not save Personal Soul");
      setSoulOpen(false);
      shell.toast("Personal Soul saved", { tone: "success" });
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not save Personal Soul");
    } finally {
      setSaving(false);
    }
  };

  const saveMemoryDoc = async (targetPath: string, content: string) => {
    if (!deskId || !workspaceId || !targetPath.trim()) return;
    setSaving(true);
    try {
      const target = await shell.call<{ memory_binding: { collection_public_id: string } }>(
        "/conversations/memory/target",
        {
          method: "POST",
          body: { public_id: deskId, workspace_public_id: workspaceId, path: targetPath },
        },
      );
      const existing = currentDoc && currentDoc.path === targetPath ? currentDoc : null;
      const saved = await shell.call<{ memory: MemoryDocument }>("/conversations/memory/write", {
        method: "POST",
        body: {
          public_id: deskId,
          workspace_public_id: workspaceId,
          path: targetPath,
          content,
          expected_collection_public_id: target.memory_binding.collection_public_id,
          expected_public_id: existing ? existing.public_id : null,
          expected_lock_version: existing ? existing.lock_version : null,
        },
      });
      setCurrentDoc(saved.memory);
      setSelectedPath(targetPath);
      setDocContentDraft(saved.memory.content);
      setEditingDoc(false);
      setNewPageOpen(false);
      shell.toast(`Saved ${targetPath}`, { tone: "success" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not save memory page");
    } finally {
      setSaving(false);
    }
  };

  const deleteMemoryDoc = async () => {
    if (!deskId || !workspaceId || !currentDoc) return;
    setSaving(true);
    try {
      const target = await shell.call<{ memory_binding: { collection_public_id: string } }>(
        "/conversations/memory/target",
        {
          method: "POST",
          body: { public_id: deskId, workspace_public_id: workspaceId, path: currentDoc.path },
        },
      );
      await shell.call("/conversations/memory/delete", {
        method: "POST",
        body: {
          public_id: deskId,
          workspace_public_id: workspaceId,
          path: currentDoc.path,
          expected_collection_public_id: target.memory_binding.collection_public_id,
          expected_public_id: currentDoc.public_id,
          expected_lock_version: currentDoc.lock_version,
        },
      });
      shell.toast(`Deleted ${currentDoc.path}`, { tone: "success" });
      setCurrentDoc(null);
      setSelectedPath(null);
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not delete memory page");
    } finally {
      setSaving(false);
    }
  };

  const filteredMemory = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    return memoryEntries.filter((entry) => {
      if (scopeFilter !== "all" && !entry.path.startsWith(`${scopeFilter}/`)) return false;
      if (q && !entry.path.toLowerCase().includes(q)) return false;
      return true;
    });
  }, [memoryEntries, scopeFilter, searchQuery]);

  const groupedMemory = useMemo(() => {
    const groups = new Map<string, MemoryIndexEntry[]>();
    for (const entry of filteredMemory) {
      const prefix = entry.path.includes("/") ? entry.path.split("/")[0] : "root";
      const list = groups.get(prefix) || [];
      list.push(entry);
      groups.set(prefix, list);
    }
    return [...groups.entries()];
  }, [filteredMemory]);

  const allInstalledSkills = useMemo<InstalledSkillRow[]>(() => {
    const agentRows = (skillsPayload.agent || []).map((r) => ({ ...r, scope: "agent" as const }));
    const wsRows = (skillsPayload.workspace || []).map((r) => ({ ...r, scope: "workspace" as const }));
    return [...agentRows, ...wsRows];
  }, [skillsPayload]);

  const inspectSkill = useCallback(
    async (scope: "agent" | "workspace", name: string) => {
      setSelectedSkill({ scope, name });
      try {
        const res = await shell.call<{ memory?: { content?: string } }>(
          `/skills/show?scope=${encodeURIComponent(scope)}&name=${encodeURIComponent(name)}`,
        );
        setSkillBody(res.memory?.content || "");
      } catch {
        setSkillBody("");
      }
    },
    [shell],
  );

  useEffect(() => {
    if (mode === "skills" && allInstalledSkills.length > 0 && !selectedSkill) {
      inspectSkill(allInstalledSkills[0].scope, allInstalledSkills[0].name);
    }
  }, [allInstalledSkills, inspectSkill, mode, selectedSkill]);

  const approveDraft = async (draft: SkillDraft) => {
    setSaving(true);
    try {
      await shell.call("/skills/drafts/approve", {
        method: "POST",
        body: { public_id: draft.public_id, revision: draft.revision },
      });
      shell.toast(`Published skill /${draft.name}`, { tone: "success" });
      await refresh();
      inspectSkill(draft.scope, draft.name);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not approve skill draft");
    } finally {
      setSaving(false);
    }
  };

  const dismissDraft = async (draft: SkillDraft) => {
    setSaving(true);
    try {
      await shell.call("/skills/drafts/dismiss", {
        method: "POST",
        body: { public_id: draft.public_id },
      });
      shell.toast(`Dismissed draft ${draft.name}`, { tone: "info" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not dismiss skill draft");
    } finally {
      setSaving(false);
    }
  };

  const saveSkill = async () => {
    const col = skillsPayload.collections?.[authorScope];
    if (!col || !authorName.trim() || !authorContent.trim()) return;
    setSaving(true);
    try {
      const list = authorScope === "agent" ? skillsPayload.agent || [] : skillsPayload.workspace || [];
      const existing = list.find((r) => r.name === authorName.trim());
      await shell.call("/skills/push", {
        method: "POST",
        body: {
          scope: authorScope,
          name: authorName.trim(),
          description: authorDesc.trim(),
          content: authorContent,
          expected_collection_public_id: col.public_id,
          expected_public_id: existing ? existing.public_id : null,
          expected_lock_version: existing ? existing.lock_version : null,
        },
      });
      setAuthorOpen(false);
      shell.toast(`Saved skill /${authorName.trim()}`, { tone: "success" });
      await refresh();
      inspectSkill(authorScope, authorName.trim());
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not save skill");
    } finally {
      setSaving(false);
    }
  };

  const removeSkill = async (row: InstalledSkillRow) => {
    setSaving(true);
    try {
      await shell.call("/skills/rm", {
        method: "POST",
        body: {
          scope: row.scope,
          name: row.name,
          expected_collection_public_id: row.collection_public_id,
          expected_public_id: row.public_id,
          expected_lock_version: row.lock_version,
        },
      });
      setSelectedSkill(null);
      shell.toast(`Removed /${row.name}`, { tone: "success" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not remove skill");
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="sa-workbench sa-animate-in">
      {/* Header */}
      <header className="flex flex-wrap items-center justify-between gap-3 border-b border-line px-6 py-4">
        <div className="flex flex-wrap items-center gap-4">
          <div>
            <h1 className="text-lg font-semibold tracking-tight text-ink">Knowledge</h1>
            <p className="mt-0.5 text-xs text-ink-2">
              Byte-stable index memory (`speaker/`, `agent/`, `workspace/`) and human-governed reusable skills.
            </p>
          </div>

          {/* Segmented Mode Switcher */}
          <div className="inline-flex rounded-xl border border-line bg-module p-0.5">
            <button
              type="button"
              onClick={() => setMode("memory")}
              className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-medium transition-colors ${
                mode === "memory" ? "bg-surface text-ink shadow-xs" : "text-ink-2 hover:text-ink"
              }`}
            >
              <BookOpen className="h-3.5 w-3.5" />
              Memory Wiki
              <span className="rounded-full bg-module px-1.5 text-[10.5px] text-ink-3">
                {memoryEntries.length}
              </span>
            </button>
            <button
              type="button"
              onClick={() => setMode("skills")}
              className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-medium transition-colors ${
                mode === "skills" ? "bg-surface text-ink shadow-xs" : "text-ink-2 hover:text-ink"
              }`}
            >
              <Wrench className="h-3.5 w-3.5" />
              Skills
              {drafts.length > 0 ? (
                <span className="rounded-full bg-warn-soft px-1.5 text-[10.5px] font-semibold text-warn-ink">
                  {drafts.length} draft{drafts.length === 1 ? "" : "s"}
                </span>
              ) : (
                <span className="rounded-full bg-module px-1.5 text-[10.5px] text-ink-3">
                  {allInstalledSkills.length}
                </span>
              )}
            </button>
          </div>
        </div>

        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={loadSoul}
            className="inline-flex items-center gap-1.5 rounded-lg border border-line bg-surface px-3 py-1.5 text-xs font-medium text-ink hover:bg-hover"
          >
            <Sparkles className="h-3.5 w-3.5 text-brand" /> Personal Soul
          </button>

          {mode === "memory" ? (
            <button
              type="button"
              onClick={() => {
                setNewPagePath("speaker/");
                setDocContentDraft("# ");
                setNewPageOpen(true);
              }}
              className="inline-flex items-center gap-1.5 rounded-lg bg-brand px-3 py-1.5 text-xs font-medium text-brand-ink hover:opacity-90"
            >
              <Plus className="h-3.5 w-3.5" /> New page
            </button>
          ) : (
            <button
              type="button"
              onClick={() => {
                setAuthorName("");
                setAuthorDesc("");
                setAuthorContent("");
                setAuthorOpen(true);
              }}
              className="inline-flex items-center gap-1.5 rounded-lg bg-brand px-3 py-1.5 text-xs font-medium text-brand-ink hover:opacity-90"
            >
              <Plus className="h-3.5 w-3.5" /> Author skill
            </button>
          )}

          <button
            type="button"
            aria-label="Refresh"
            onClick={() => refresh()}
            className="rounded-lg border border-line bg-surface p-1.5 text-ink-2 hover:bg-hover hover:text-ink"
          >
            <RefreshCw className="h-4 w-4" />
          </button>
        </div>
      </header>

      {error ? (
        <div role="alert" className="mx-6 mt-3 rounded-xl border border-danger/30 bg-danger-soft px-4 py-2.5 text-xs text-danger">
          {error}
        </div>
      ) : null}

      {mode === "memory" ? (
        /* Two-Pane Memory Folder-Tree Wiki */
        <div className="grid min-h-0 flex-1 grid-cols-1 lg:grid-cols-[310px_minmax(0,1fr)]">
          {/* Left Tree Rail */}
          <aside className="flex min-h-0 flex-col border-b border-line bg-surface/50 lg:border-r lg:border-b-0">
            <div className="space-y-2 border-b border-line p-3.5">
              <div className="relative">
                <Search className="pointer-events-none absolute top-2.5 left-2.5 h-3.5 w-3.5 text-ink-3" />
                <input
                  type="text"
                  value={searchQuery}
                  onChange={(e) => setSearchQuery(e.target.value)}
                  placeholder="Filter memory paths…"
                  className="w-full rounded-lg border border-line bg-surface py-1.5 pr-3 pl-8 text-xs text-ink placeholder:text-ink-3 focus:border-brand focus:outline-none"
                />
              </div>
              <div className="flex flex-wrap gap-1">
                {(
                  [
                    ["all", "All"],
                    ["speaker", "speaker/"],
                    ["agent", "agent/"],
                    ["workspace", "workspace/"],
                  ] as const
                ).map(([s, label]) => (
                  <button
                    key={s}
                    type="button"
                    onClick={() => setScopeFilter(s)}
                    className={`rounded-md px-2 py-1 text-[11px] font-medium ${
                      scopeFilter === s ? "bg-nav-active text-ink" : "text-ink-3 hover:text-ink"
                    }`}
                  >
                    {label}
                  </button>
                ))}
              </div>
            </div>

            <div className="min-h-0 flex-1 space-y-3 overflow-y-auto p-3">
              {groupedMemory.length === 0 ? (
                <div className="py-10 text-center text-xs text-ink-3">
                  No memory pages yet. As you talk on Personal Desk, rho maintains structured notes here.
                </div>
              ) : (
                groupedMemory.map(([folder, items]) => (
                  <div key={folder}>
                    <div className="mb-1 flex items-center gap-1.5 px-2 text-[11px] font-semibold uppercase tracking-wider text-ink-3">
                      <Folder className="h-3.5 w-3.5" />
                      <span>{folder}/</span>
                    </div>
                    <div className="space-y-0.5">
                      {items.map((item) => {
                        const shortName = item.path.startsWith(`${folder}/`)
                          ? item.path.slice(folder.length + 1)
                          : item.path;
                        const active = item.path === selectedPath;
                        return (
                          <button
                            key={item.path}
                            type="button"
                            onClick={() => openMemoryDocument(item.path)}
                            className={`flex w-full items-center justify-between gap-2 rounded-lg px-2.5 py-1.5 text-left text-xs transition-colors ${
                              active
                                ? "bg-brand-soft/60 font-semibold text-brand"
                                : "text-ink hover:bg-nav-hover"
                            }`}
                          >
                            <span className="flex min-w-0 items-center gap-1.5">
                              <FileText className="h-3.5 w-3.5 shrink-0 opacity-70" />
                              <span className="truncate">{shortName}</span>
                            </span>
                            <span className="shrink-0 font-mono text-[10px] text-ink-3">
                              {item.bytesize}B
                            </span>
                          </button>
                        );
                      })}
                    </div>
                  </div>
                ))
              )}
            </div>
          </aside>

          {/* Right Wiki Reader / Editor */}
          <section className="flex min-h-0 flex-col">
            {!selectedPath ? (
              <div className="flex flex-1 flex-col items-center justify-center p-8 text-center text-ink-3">
                <BookOpen className="mb-2 h-8 w-8 opacity-45" />
                <div className="text-sm font-medium text-ink-2">Select a memory page</div>
                <div className="mt-1 text-xs">
                  Index mode injects only path names and byte sizes into prompts; full pages load on demand.
                </div>
              </div>
            ) : (
              <>
                <div className="flex flex-wrap items-center justify-between gap-3 border-b border-line bg-surface px-6 py-3">
                  <div className="flex items-center gap-2">
                    <code className="rounded-md bg-module px-2 py-0.5 font-mono text-xs font-semibold text-ink">
                      {selectedPath}
                    </code>
                    {currentDoc?.bytesize != null ? (
                      <span className="text-[11px] text-ink-3">{currentDoc.bytesize} bytes</span>
                    ) : null}
                  </div>
                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      onClick={() => setEditingDoc((e) => !e)}
                      className="inline-flex items-center gap-1.5 rounded-lg border border-line bg-surface px-2.5 py-1 text-xs font-medium text-ink hover:bg-hover"
                    >
                      {editingDoc ? <Eye className="h-3.5 w-3.5" /> : <Edit3 className="h-3.5 w-3.5" />}
                      {editingDoc ? "Preview" : "Edit"}
                    </button>
                    {editingDoc ? (
                      <button
                        type="button"
                        disabled={saving}
                        onClick={() => saveMemoryDoc(selectedPath, docContentDraft)}
                        className="rounded-lg bg-brand px-3 py-1 text-xs font-medium text-brand-ink"
                      >
                        Save changes
                      </button>
                    ) : null}
                    {currentDoc ? (
                      <button
                        type="button"
                        aria-label="Delete memory document"
                        onClick={deleteMemoryDoc}
                        className="rounded-lg p-1.5 text-ink-3 hover:bg-danger-soft hover:text-danger"
                      >
                        <Trash2 className="h-3.5 w-3.5" />
                      </button>
                    ) : null}
                  </div>
                </div>

                <div className="min-h-0 flex-1 overflow-y-auto p-6">
                  {editingDoc ? (
                    <textarea
                      value={docContentDraft}
                      onChange={(e) => setDocContentDraft(e.target.value)}
                      rows={18}
                      className="h-full min-h-[320px] w-full rounded-xl border border-line bg-surface p-4 font-mono text-xs leading-relaxed text-ink focus:border-brand focus:outline-none"
                    />
                  ) : (
                    <div className="mx-auto max-w-3xl rounded-2xl border border-line bg-surface p-6">
                      <SimpleMarkdown text={docContentDraft} />
                    </div>
                  )}
                </div>
              </>
            )}
          </section>
        </div>
      ) : (
        <SkillsProposalsPane
          drafts={drafts}
          allInstalledSkills={allInstalledSkills}
          projectSkills={skillsPayload.project || []}
          selectedSkill={selectedSkill}
          skillBody={skillBody}
          saving={saving}
          onInspectSkill={inspectSkill}
          onApproveDraft={approveDraft}
          onDismissDraft={dismissDraft}
          onEditSkill={(row) => {
            setAuthorScope(row.scope);
            setAuthorName(row.name);
            setAuthorDesc(row.description || "");
            setAuthorContent(skillBody);
            setAuthorOpen(true);
          }}
          onRemoveSkill={removeSkill}
        />
      )}

      {/* New Memory Page Modal */}
      <Modal
        open={newPageOpen}
        onClose={() => setNewPageOpen(false)}
        title="New memory page"
        description="Write a durable Markdown page under speaker/, agent/, or workspace/."
      >
        <form
          className="space-y-4"
          onSubmit={(e) => {
            e.preventDefault();
            saveMemoryDoc(newPagePath.trim(), docContentDraft);
          }}
        >
          <div>
            <label className="block text-xs font-medium text-ink mb-1">Logical path</label>
            <input
              type="text"
              required
              value={newPagePath}
              onChange={(e) => setNewPagePath(e.target.value)}
              placeholder="speaker/profile.md or workspace/projects/alpha.md"
              className="w-full rounded-lg border border-line bg-surface px-3 py-2 font-mono text-xs text-ink"
            />
          </div>
          <div>
            <label className="block text-xs font-medium text-ink mb-1">Markdown content</label>
            <textarea
              rows={8}
              required
              value={docContentDraft}
              onChange={(e) => setDocContentDraft(e.target.value)}
              className="w-full rounded-lg border border-line bg-surface p-3 font-mono text-xs text-ink"
            />
          </div>
          <div className="flex justify-end gap-2 border-t border-line pt-3">
            <button
              type="button"
              onClick={() => setNewPageOpen(false)}
              className="rounded-lg border border-line px-3.5 py-1.5 text-xs font-medium text-ink"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={saving}
              className="rounded-lg bg-brand px-4 py-1.5 text-xs font-medium text-brand-ink"
            >
              Create page
            </button>
          </div>
        </form>
      </Modal>

      {/* Personal Soul Modal */}
      <Modal
        open={soulOpen}
        onClose={() => setSoulOpen(false)}
        title="Personal Soul (Standing Persona)"
        description="Your account-wide communication preferences and standing instructions across every conversation."
      >
        {!soulAvailable ? (
          <p className="text-xs text-ink-2 py-4">
            Sign in with your Nexus Human account in Settings → General to edit your Personal Soul.
          </p>
        ) : (
          <form
            className="space-y-4"
            onSubmit={(e) => {
              e.preventDefault();
              saveSoul();
            }}
          >
            <textarea
              rows={7}
              value={soulText}
              onChange={(e) => setSoulText(e.target.value)}
              placeholder="e.g. Reply concisely in Chinese unless writing code; surface conclusions and trade-offs first."
              className="w-full rounded-xl border border-line bg-surface p-3 text-xs leading-relaxed text-ink focus:border-brand focus:outline-none"
            />
            <div className="flex justify-end gap-2 border-t border-line pt-3">
              <button
                type="button"
                onClick={() => setSoulOpen(false)}
                className="rounded-lg border border-line px-3.5 py-1.5 text-xs font-medium text-ink"
              >
                Close
              </button>
              <button
                type="submit"
                disabled={saving}
                className="rounded-lg bg-brand px-4 py-1.5 text-xs font-medium text-brand-ink"
              >
                Save Soul
              </button>
            </div>
          </form>
        )}
      </Modal>

      <AuthorSkillModal
        open={authorOpen}
        saving={saving}
        scope={authorScope}
        name={authorName}
        description={authorDesc}
        content={authorContent}
        onChangeScope={setAuthorScope}
        onChangeName={setAuthorName}
        onChangeDescription={setAuthorDesc}
        onChangeContent={setAuthorContent}
        onClose={() => setAuthorOpen(false)}
        onSubmit={saveSkill}
      />
    </div>
  );
}
