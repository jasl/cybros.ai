import type { ReactNode } from "react";

interface SimpleMarkdownProps {
  text: string;
  className?: string;
}

function renderInline(line: string): ReactNode[] {
  const tokens: ReactNode[] = [];
  const pattern = /(`[^`]+`|\*\*[^*]+\*\*|\[[^\]]+\]\(https?:\/\/[^)\s]+\))/g;
  let lastIndex = 0;
  let match: RegExpExecArray | null = pattern.exec(line);
  let key = 0;

  while (match !== null) {
    if (match.index > lastIndex) {
      tokens.push(line.slice(lastIndex, match.index));
    }
    const raw = match[0];
    if (raw.startsWith("`")) {
      tokens.push(
        <code
          key={key++}
          className="rounded px-1.5 py-0.5 font-mono text-[0.88em]"
          style={{ background: "var(--code-inline)", border: "1px solid var(--line-2)" }}
        >
          {raw.slice(1, -1)}
        </code>,
      );
    } else if (raw.startsWith("**")) {
      tokens.push(
        <strong key={key++} className="font-semibold text-ink">
          {raw.slice(2, -2)}
        </strong>,
      );
    } else {
      const linkMatch = /^\[([^\]]+)\]\((https?:\/\/[^)\s]+)\)$/.exec(raw);
      if (linkMatch) {
        tokens.push(
          <a
            key={key++}
            href={linkMatch[2]}
            target="_blank"
            rel="noopener noreferrer"
            className="text-brand underline underline-offset-2 hover:opacity-80"
          >
            {linkMatch[1]}
          </a>,
        );
      } else {
        tokens.push(raw);
      }
    }
    lastIndex = pattern.lastIndex;
    match = pattern.exec(line);
  }

  if (lastIndex < line.length) {
    tokens.push(line.slice(lastIndex));
  }
  return tokens;
}

export function SimpleMarkdown({ text, className = "" }: SimpleMarkdownProps) {
  const blocks: ReactNode[] = [];
  const lines = (text || "").replace(/\r\n/g, "\n").split("\n");
  let i = 0;
  let key = 0;

  while (i < lines.length) {
    const line = lines[i];

    if (line.trimStart().startsWith("```")) {
      const lang = line.trimStart().slice(3).trim();
      const codeLines: string[] = [];
      i += 1;
      while (i < lines.length && !lines[i].trimStart().startsWith("```")) {
        codeLines.push(lines[i]);
        i += 1;
      }
      i += 1;
      blocks.push(
        <div
          key={key++}
          className="my-2.5 overflow-x-auto rounded-xl border border-line p-3 font-mono text-xs leading-relaxed"
          style={{ background: "var(--code-block)" }}
        >
          {lang ? <div className="mb-1.5 text-[10px] uppercase tracking-wider text-ink-3">{lang}</div> : null}
          <pre className="m-0 whitespace-pre-wrap break-words">{codeLines.join("\n")}</pre>
        </div>,
      );
      continue;
    }

    if (/^#{1,3}\s+/.test(line)) {
      const level = /^#+/.exec(line)?.[0].length ?? 1;
      const headingText = line.replace(/^#{1,3}\s+/, "");
      const sizeClass =
        level === 1 ? "text-base font-semibold mt-3 mb-1.5" : level === 2 ? "text-sm font-semibold mt-2.5 mb-1" : "text-xs font-semibold uppercase tracking-wide text-ink-2 mt-2 mb-1";
      blocks.push(
        <div key={key++} className={`${sizeClass} text-ink`}>
          {renderInline(headingText)}
        </div>,
      );
      i += 1;
      continue;
    }

    if (/^\s*[-*]\s+/.test(line)) {
      const items: string[] = [];
      while (i < lines.length && /^\s*[-*]\s+/.test(lines[i])) {
        items.push(lines[i].replace(/^\s*[-*]\s+/, ""));
        i += 1;
      }
      blocks.push(
        <ul key={key++} className="my-1.5 list-disc space-y-1 pl-5 text-ink">
          {items.map((item, idx) => (
            <li key={idx}>{renderInline(item)}</li>
          ))}
        </ul>,
      );
      continue;
    }

    if (!line.trim()) {
      i += 1;
      continue;
    }

    const paragraph: string[] = [];
    while (
      i < lines.length &&
      lines[i].trim() !== "" &&
      !lines[i].trimStart().startsWith("```") &&
      !/^#{1,3}\s+/.test(lines[i]) &&
      !/^\s*[-*]\s+/.test(lines[i])
    ) {
      paragraph.push(lines[i]);
      i += 1;
    }
    blocks.push(
      <p key={key++} className="my-1.5 whitespace-pre-wrap break-words leading-relaxed text-ink">
        {renderInline(paragraph.join("\n"))}
      </p>,
    );
  }

  return <div className={`text-[13.5px] ${className}`}>{blocks}</div>;
}
