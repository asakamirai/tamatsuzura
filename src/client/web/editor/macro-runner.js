// Lazy-loaded keyboard macro recorder & virtual-state replay runner (M83 Phase 3 / P-BOOT-03).
// Bundled into a standalone macro-runner.<hash>.js chunk with zero @codemirror/* imports
// (CodeMirror primitives are injected via `deps` from editor-entry.js to avoid singleton duplication).

import {
  MAX_MACRO_DOC_BYTES,
  MAX_MACRO_REPEAT_COUNT,
  MAX_MACRO_STEPS,
  QUICK_SLOT_ID,
  appendRecordedStep,
  applyEditorCommandToDoc,
  clampUtf16Boundary,
  computeMinimalDocChange,
  createReplaySnapshot,
  evaluateReplayContinuation,
  findLastMatchBefore,
  mapKeyEventToEditorCommand,
  normalizeMacroStep,
  normalizeMacroSteps,
  snapshotFingerprint,
  utf8ByteLength,
} from "../macro-engine.js";

export { mapKeyEventToEditorCommand };

function expandRegexReplacement(template, matchArr) {
  if (!matchArr || !Array.isArray(matchArr)) {
    return template;
  }
  return template.replace(/\$([$&]|\d\d?)/g, (full, token) => {
    if (token === "$") {
      return "$";
    }
    if (token === "&") {
      return matchArr[0] || "";
    }
    const idx = Number(token);
    if (idx > 0 && idx < matchArr.length) {
      return matchArr[idx] || "";
    }
    return full;
  });
}

export function createMacroRunner(manager, deps) {
  const mdEdit = deps.markdownEdit;
  const markdownSupportOnly = new deps.LanguageSupport(deps.markdownLanguage);

  const runner = {
    clearReplayChunkTimer() {
      if (manager.macroReplayChunkTimer) {
        clearTimeout(manager.macroReplayChunkTimer);
        manager.macroReplayChunkTimer = 0;
      }
    },

    recordCommittedText(committed) {
      if (!committed || !manager.macroRecording || manager.isApplyingRemote || manager.macroReplaySession) {
        return;
      }
      manager.macroLastComposedText = committed;
      manager.macroLastComposedAt = Date.now();
      runner.recordStep({ type: "insertText", text: committed });
    },

    recordStep(rawStep) {
      if (!manager.macroRecording || manager.isApplyingRemote || manager.macroReplaySession) {
        return;
      }
      const res = appendRecordedStep(manager.macroRecordedSteps, rawStep, {
        maxSteps: MAX_MACRO_STEPS,
      });
      if (res.truncated) {
        manager.macroRecordingTruncated = true;
      }
      if (res.added) {
        manager.macroRecordedSteps = res.steps;
        manager.emit({
          type: "macroRecordingState",
          recordId: manager.macroRecordingId,
          recording: true,
          stepCount: manager.macroRecordedSteps.length,
        });
      }
    },

    startRecording(recordId, slotId) {
      const recId = Number(recordId) || 0;
      if (!manager.view || manager.currentReadOnly || manager.macroReplaySession) {
        manager.emit({
          type: "macroRecordingState",
          recordId: recId,
          recording: false,
          stepCount: 0,
        });
        return;
      }
      manager.macroRecording = true;
      manager.macroRecordingId = recId;
      manager.macroRecordingSlotId =
        typeof slotId === "string" && slotId.trim().length > 0 ? slotId.trim() : QUICK_SLOT_ID;
      manager.macroRecordedSteps = [];
      manager.macroRecordingTruncated = false;
      manager.resetMacroCompositionTracking();
      manager.macroLastComposedText = "";
      manager.macroLastComposedAt = 0;
      manager.emit({
        type: "macroRecordingState",
        recordId: manager.macroRecordingId,
        recording: true,
        stepCount: 0,
      });
    },

    stopRecording() {
      if (!manager.macroRecording) {
        manager.emit({
          type: "macroRecordingState",
          recordId: manager.macroRecordingId,
          recording: false,
          stepCount: 0,
        });
        return;
      }
      if (typeof manager.flushPendingImeMacroFallback === "function") {
        manager.flushPendingImeMacroFallback();
      }
      const recId = manager.macroRecordingId;
      const slotId = manager.macroRecordingSlotId || QUICK_SLOT_ID;
      const steps = manager.macroRecordedSteps.slice();
      const truncated = manager.macroRecordingTruncated;
      manager.macroRecording = false;
      manager.macroRecordedSteps = [];
      manager.macroRecordingTruncated = false;
      manager.resetMacroCompositionTracking();
      manager.macroLastComposedText = "";
      manager.macroLastComposedAt = 0;
      manager.emit({
        type: "macroRecordingState",
        recordId: recId,
        recording: false,
        stepCount: 0,
      });
      manager.emit({
        type: "macroRecorded",
        recordId: recId,
        slotId,
        steps,
        truncated,
      });
    },

    cancelRecording() {
      const wasRecording = manager.macroRecording;
      const recId = manager.macroRecordingId;
      if (typeof manager.resetImeAutoCloseState === "function") {
        manager.resetImeAutoCloseState({ flushMacroFallback: false });
      }
      manager.macroRecording = false;
      manager.macroRecordedSteps = [];
      manager.macroRecordingTruncated = false;
      manager.resetMacroCompositionTracking();
      manager.macroLastComposedText = "";
      manager.macroLastComposedAt = 0;
      if (wasRecording) {
        manager.emit({
          type: "macroRecordingState",
          recordId: recId,
          recording: false,
          stepCount: 0,
        });
      }
    },

    appendStepFromWasm(rawStep) {
      if (!manager.macroRecording || manager.macroReplaySession) {
        return;
      }
      const normalized = normalizeMacroStep(rawStep);
      if (!normalized) {
        return;
      }
      const res = appendRecordedStep(manager.macroRecordedSteps, normalized, {
        maxSteps: MAX_MACRO_STEPS,
        coalesceText: false,
      });
      if (res.truncated) {
        manager.macroRecordingTruncated = true;
      }
      if (res.added) {
        manager.macroRecordedSteps = res.steps;
        manager.emit({
          type: "macroRecordingState",
          recordId: manager.macroRecordingId,
          recording: true,
          stepCount: manager.macroRecordedSteps.length,
        });
      }
    },

    exceedsDocLimit(docOrText) {
      if (typeof docOrText === "string") {
        if (docOrText.length > MAX_MACRO_DOC_BYTES) {
          return true;
        }
        if (docOrText.length * 4 <= MAX_MACRO_DOC_BYTES) {
          return false;
        }
        return utf8ByteLength(docOrText) > MAX_MACRO_DOC_BYTES;
      }
      if (!docOrText) {
        return false;
      }
      if (docOrText.length > MAX_MACRO_DOC_BYTES) {
        return true;
      }
      if (docOrText.length * 4 <= MAX_MACRO_DOC_BYTES) {
        return false;
      }
      if (typeof docOrText.iter === "function") {
        let totalBytes = 0;
        const iter = docOrText.iter();
        while (!iter.next().done) {
          totalBytes += utf8ByteLength(iter.value);
          if (totalBytes > MAX_MACRO_DOC_BYTES) {
            return true;
          }
        }
        return false;
      }
      return utf8ByteLength(docOrText.toString()) > MAX_MACRO_DOC_BYTES;
    },

    applyMarkdownActionToVirtualState(workState, action, format) {
      if (!action || typeof action.kind !== "string") {
        return { state: workState, sizeLimitExceeded: false };
      }
      const sel = workState.selection.main;
      const from = Math.min(sel.anchor, sel.head);
      const to = Math.max(sel.anchor, sel.head);

      if (action.kind === "wrapSelection") {
        const selected = workState.sliceDoc(from, to);
        const insert = action.open + selected + action.close;
        const nextState = workState.update({
          changes: { from, to, insert },
          selection: { anchor: from + action.open.length, head: to + action.open.length },
        }).state;
        if (runner.exceedsDocLimit(nextState.doc)) {
          return { state: workState, sizeLimitExceeded: true };
        }
        return { state: nextState, sizeLimitExceeded: false };
      }

      const allowInPlainText =
        action.kind === "insertRuby" ||
        (action.kind === "inlineFormat" && action.format === "bouten");
      if (format !== "markdown" && !allowInPlainText) {
        return { state: workState, sizeLimitExceeded: false };
      }

      if (action.kind === "insertSnippet") {
        let spec;
        if (action.isLinePrefix) {
          const startLine = workState.doc.lineAt(from).number;
          const endPos = to > from && workState.doc.lineAt(to).from === to ? to - 1 : to;
          const endLine = workState.doc.lineAt(endPos).number;
          const changes = [];
          for (let ln = startLine; ln <= endLine; ln += 1) {
            const line = workState.doc.line(ln);
            changes.push({ from: line.from, to: line.from, insert: action.prefix });
          }
          const addedTotal = action.prefix.length * (endLine - startLine + 1);
          spec = {
            changes,
            selection: { anchor: from + action.prefix.length, head: to + addedTotal },
          };
        } else {
          const selectedText = workState.sliceDoc(from, to);
          const insertText = action.prefix + selectedText + action.suffix;
          const cursorStart = from + action.prefix.length;
          const cursorEnd = cursorStart + selectedText.length;
          spec = {
            changes: { from, to, insert: insertText },
            selection: { anchor: cursorStart, head: cursorEnd },
          };
        }
        const nextState = workState.update(spec).state;
        if (runner.exceedsDocLimit(nextState.doc)) {
          return { state: workState, sizeLimitExceeded: true };
        }
        return { state: nextState, sizeLimitExceeded: false };
      }

      let res = null;
      if (action.kind === "inlineFormat") {
        const sliceFrom = workState.doc.lineAt(from).from;
        const sliceTo = workState.doc.lineAt(to).to;
        const slice = workState.sliceDoc(sliceFrom, sliceTo);
        res = mdEdit.computeToggleInlineFormat(
          slice,
          sel.anchor - sliceFrom,
          sel.head - sliceFrom,
          action.format,
          sliceFrom
        );
      } else if (action.kind === "heading") {
        const sliceFrom = workState.doc.lineAt(from).from;
        const sliceTo = workState.doc.lineAt(to).to;
        const slice = workState.sliceDoc(sliceFrom, sliceTo);
        res = mdEdit.computeSetHeadingLevel(
          slice,
          sel.anchor - sliceFrom,
          sel.head - sliceFrom,
          action.level,
          sliceFrom
        );
      } else if (action.kind === "listFormat") {
        const sliceFrom = workState.doc.lineAt(from).from;
        const sliceTo = workState.doc.lineAt(to).to;
        const slice = workState.sliceDoc(sliceFrom, sliceTo);
        res = mdEdit.computeToggleListFormat(
          slice,
          sel.anchor - sliceFrom,
          sel.head - sliceFrom,
          action.format,
          sliceFrom
        );
      } else if (action.kind === "toggleBlockquote") {
        const sliceFrom = workState.doc.lineAt(from).from;
        const sliceTo = workState.doc.lineAt(to).to;
        const slice = workState.sliceDoc(sliceFrom, sliceTo);
        res = mdEdit.computeToggleBlockquote(
          slice,
          sel.anchor - sliceFrom,
          sel.head - sliceFrom,
          sliceFrom
        );
      } else if (action.kind === "toggleTaskDone") {
        const sliceFrom = workState.doc.lineAt(from).from;
        const sliceTo = workState.doc.lineAt(to).to;
        const slice = workState.sliceDoc(sliceFrom, sliceTo);
        res = mdEdit.computeToggleTaskCompletion(
          slice,
          sel.anchor - sliceFrom,
          sel.head - sliceFrom,
          sliceFrom
        );
      } else if (action.kind === "insertLink") {
        const slice = workState.sliceDoc(from, to);
        res = mdEdit.computeInsertLink(slice, sel.anchor - from, sel.head - from, from);
      } else if (action.kind === "insertRuby") {
        const slice = workState.sliceDoc(from, to);
        res = mdEdit.computeInsertRuby(
          slice,
          sel.anchor - from,
          sel.head - from,
          action.opener,
          action.readOpen,
          action.readClose,
          from
        );
      }
      if (!res) {
        return { state: workState, sizeLimitExceeded: false };
      }
      const nextState = workState.update({
        changes: res.changes,
        selection: res.selection,
      }).state;
      if (runner.exceedsDocLimit(nextState.doc)) {
        return { state: workState, sizeLimitExceeded: true };
      }
      return { state: nextState, sizeLimitExceeded: false };
    },

    createWorkState(doc, selection, format) {
      return deps.EditorState.create({
        doc,
        selection,
        extensions: format === "markdown" ? [markdownSupportOnly] : [],
      });
    },

    runVirtualMarkdownCommand(workState, mdCmd) {
      const main = workState.selection.main;
      const needUpto = Math.min(workState.doc.length, main.to + 256);
      let stateForCmd = workState;
      if (deps.syntaxTree(stateForCmd).length < main.to) {
        deps.ensureSyntaxTree(stateForCmd, needUpto, 100);
        stateForCmd = stateForCmd.update({}).state;
      }
      if (deps.syntaxTree(stateForCmd).length >= main.to) {
        let nextState = stateForCmd;
        const handled = mdCmd({
          state: stateForCmd,
          dispatch: (tr) => {
            nextState = tr.state;
          },
        });
        return handled ? { handled: true, state: nextState } : { handled: false, state: workState };
      }
      const startLineNum = workState.doc.lineAt(main.from).number;
      let sliceStartLine = startLineNum;
      const minLineFrom = Math.max(0, main.from - 2048);
      const hardMinFrom = Math.max(0, main.from - 8192);
      while (sliceStartLine > 1) {
        const prevLine = workState.doc.line(sliceStartLine - 1);
        if (prevLine.from < minLineFrom && prevLine.text.trim().length === 0) {
          break;
        }
        if (prevLine.from < hardMinFrom) {
          break;
        }
        sliceStartLine -= 1;
      }
      const endLineNum = Math.min(workState.doc.lines, workState.doc.lineAt(main.to).number + 2);
      const sliceFrom = workState.doc.line(sliceStartLine).from;
      const sliceTo = workState.doc.line(endLineNum).to;
      const sliceText = workState.sliceDoc(sliceFrom, sliceTo);
      let localState = runner.createWorkState(
        sliceText,
        { anchor: main.anchor - sliceFrom, head: main.head - sliceFrom },
        "markdown"
      );
      deps.ensureSyntaxTree(localState, sliceText.length, 50);
      localState = localState.update({}).state;
      let localNext = localState;
      const handled = mdCmd({
        state: localState,
        dispatch: (tr) => {
          localNext = tr.state;
        },
      });
      if (!handled) {
        return { handled: false, state: workState };
      }
      const localNewText = localNext.doc.toString();
      const localDiff = computeMinimalDocChange(sliceText, localNewText);
      const localSel = localNext.selection.main;
      const spec = {
        selection: {
          anchor: sliceFrom + localSel.anchor,
          head: sliceFrom + localSel.head,
        },
      };
      if (localDiff) {
        spec.changes = {
          from: sliceFrom + localDiff.from,
          to: sliceFrom + localDiff.to,
          insert: localDiff.insert,
        };
      }
      return { handled: true, state: workState.update(spec).state };
    },

    applyStepToVirtualState(workState, step, format, searchQueryObj) {
      if (step.type === "insertText") {
        const sel = workState.selection.main;
        const from = Math.min(sel.anchor, sel.head);
        const to = Math.max(sel.anchor, sel.head);
        const nextState = workState.update({
          changes: { from, to, insert: step.text },
          selection: { anchor: from + step.text.length, head: from + step.text.length },
        }).state;
        if (runner.exceedsDocLimit(nextState.doc)) {
          return { state: workState, sizeLimitExceeded: true };
        }
        return { state: nextState };
      }

      if (step.type === "editorCmd") {
        if (
          format === "markdown" &&
          (step.command === "insertNewlineAndIndent" || step.command === "deleteCharBackward")
        ) {
          const mdCmd =
            step.command === "insertNewlineAndIndent"
              ? deps.insertNewlineContinueMarkup
              : deps.deleteMarkupBackward;
          const mdOutcome = runner.runVirtualMarkdownCommand(workState, mdCmd);
          if (mdOutcome.handled) {
            if (runner.exceedsDocLimit(mdOutcome.state.doc)) {
              return { state: workState, sizeLimitExceeded: true };
            }
            return { state: mdOutcome.state, hitLastLineBoundary: false };
          }
        }
        const res = applyEditorCommandToDoc(workState.doc, workState.selection, step.command);
        if (!res) {
          return { state: workState };
        }
        const spec = { selection: res.selection };
        if (res.changes) {
          spec.changes = res.changes;
        }
        const nextState = workState.update(spec).state;
        if (res.changes && runner.exceedsDocLimit(nextState.doc)) {
          return { state: workState, sizeLimitExceeded: true };
        }
        return { state: nextState, hitLastLineBoundary: Boolean(res.hitLastLineBoundary) };
      }

      if (step.type === "searchMove") {
        const effectiveQueryObj =
          step.search && step.search.query
            ? deps.buildSearchQueryObject({
                query: step.search.query,
                replacement: "",
                caseSensitive: Boolean(step.search.caseSensitive),
                wholeWord: Boolean(step.search.wholeWord),
                useRegex: Boolean(step.search.useRegex),
              })
            : searchQueryObj;
        if (!effectiveQueryObj || !effectiveQueryObj.valid) {
          return { state: workState, searchWrapped: true };
        }
        const sel = workState.selection.main;
        const from = Math.min(sel.anchor, sel.head);
        const to = Math.max(sel.anchor, sel.head);
        try {
          if (step.forward) {
            const cursor = effectiveQueryObj.getCursor(workState, to, workState.doc.length);
            const next = cursor.next();
            if (next.done) {
              return { state: workState, searchWrapped: true };
            }
            const nextState = workState.update({
              selection: { anchor: next.value.from, head: next.value.to },
            }).state;
            return { state: nextState };
          }
          const lastMatch = findLastMatchBefore(workState.doc, from, (start, end) => {
            const cursor = effectiveQueryObj.getCursor(workState, start, end);
            let last = null;
            let next = cursor.next();
            while (!next.done) {
              last = next.value;
              next = cursor.next();
            }
            return last;
          });
          if (!lastMatch) {
            return { state: workState, searchWrapped: true };
          }
          const nextState = workState.update({
            selection: { anchor: lastMatch.from, head: lastMatch.to },
          }).state;
          return { state: nextState };
        } catch (_err) {
          return { state: workState, searchWrapped: true };
        }
      }

      if (step.type === "searchReplace") {
        const qObj =
          step.search && step.search.query
            ? deps.buildSearchQueryObject({
                query: step.search.query,
                replacement: step.replacement || "",
                caseSensitive: Boolean(step.search.caseSensitive),
                wholeWord: Boolean(step.search.wholeWord),
                useRegex: Boolean(step.search.useRegex),
              })
            : null;
        if (!qObj || !qObj.valid) {
          return { state: workState, searchWrapped: true };
        }
        const replRaw = typeof step.replacement === "string" ? step.replacement : "";
        const isRegex = Boolean(step.search.useRegex);
        try {
          if (step.replaceAll) {
            const cursor = qObj.getCursor(workState, 0, workState.doc.length);
            const changes = [];
            let count = 0;
            let next = cursor.next();
            while (!next.done && count < 100000) {
              const m = next.value;
              const insert = isRegex ? expandRegexReplacement(replRaw, m.match) : replRaw;
              changes.push({ from: m.from, to: m.to, insert });
              count += 1;
              next = cursor.next();
            }
            if (changes.length === 0) {
              return { state: workState, searchWrapped: true };
            }
            const nextState = workState.update({ changes }).state;
            if (runner.exceedsDocLimit(nextState.doc)) {
              return { state: workState, sizeLimitExceeded: true };
            }
            return { state: nextState };
          }
          const sel = workState.selection.main;
          const from = Math.min(sel.anchor, sel.head);
          const to = Math.max(sel.anchor, sel.head);
          let targetMatch = null;
          if (to > from) {
            const selCursor = qObj.getCursor(workState, from, to);
            const firstSel = selCursor.next();
            if (!firstSel.done && firstSel.value.from === from && firstSel.value.to === to) {
              targetMatch = firstSel.value;
            }
          }
          if (!targetMatch) {
            const fwdCursor = qObj.getCursor(workState, from, workState.doc.length);
            const firstFwd = fwdCursor.next();
            if (!firstFwd.done) {
              targetMatch = firstFwd.value;
            }
          }
          if (!targetMatch) {
            return { state: workState, searchWrapped: true };
          }
          const insert = isRegex ? expandRegexReplacement(replRaw, targetMatch.match) : replRaw;
          const endPos = targetMatch.from + insert.length;
          const nextState = workState.update({
            changes: { from: targetMatch.from, to: targetMatch.to, insert },
            selection: { anchor: endPos, head: endPos },
          }).state;
          if (runner.exceedsDocLimit(nextState.doc)) {
            return { state: workState, sizeLimitExceeded: true };
          }
          return { state: nextState };
        } catch (_err) {
          return { state: workState, searchWrapped: true };
        }
      }

      if (step.type === "markdownCmd") {
        return runner.applyMarkdownActionToVirtualState(workState, step.action, format);
      }

      if (step.type === "extensionCmd") {
        return {
          state: workState,
          needExtension: {
            extensionId: step.extensionId,
            commandId: step.commandId,
            params: step.params || null,
          },
        };
      }

      return { state: workState };
    },

    startReplay(req) {
      if (!req || typeof req !== "object") {
        return;
      }
      const replayId = Number(req.replayId) || 0;
      const slotId = typeof req.slotId === "string" && req.slotId ? req.slotId : QUICK_SLOT_ID;

      if (!manager.view || manager.currentReadOnly) {
        manager.emit({
          type: "macroReplayFinished",
          payload: {
            replayId,
            slotId,
            completedIterations: 0,
            stopReason: "read_only",
            error: "",
            changed: false,
          },
        });
        return;
      }

      if (manager.macroRecording) {
        runner.cancelRecording();
      }

      if (manager.macroReplaySession) {
        runner.cancelReplay(true);
      }

      const { steps } = normalizeMacroSteps(req.steps);
      if (steps.length === 0) {
        manager.emit({
          type: "macroReplayFinished",
          payload: {
            replayId,
            slotId,
            completedIterations: 0,
            stopReason: "empty",
            error: "",
            changed: false,
          },
        });
        return;
      }

      manager.flushPendingSearch();
      const mode = req.mode === "until_end" ? "until_end" : "count";
      const rawCount = Number(req.count) || 1;
      const targetCount = Math.max(1, Math.min(MAX_MACRO_REPEAT_COUNT, Math.round(rawCount)));
      const initialState = manager.view.state;
      const initialDoc = initialState.doc.toString();
      const workState = runner.createWorkState(
        initialState.doc,
        initialState.selection,
        manager.currentFormat
      );
      const initSnap = createReplaySnapshot(workState);
      const seenFingerprints = new Set();
      const seenDocLengths = new Set();
      if (mode === "until_end") {
        seenDocLengths.add(initSnap.docLength);
        seenFingerprints.add(snapshotFingerprint(initSnap));
      }
      const searchQueryObj =
        manager.activeSearch && manager.activeSearch.query
          ? deps.buildSearchQueryObject(manager.activeSearch)
          : null;

      manager.macroReplaySession = {
        replayId,
        slotId,
        docId: manager.currentDocId,
        format: manager.currentFormat,
        steps,
        mode,
        targetCount,
        initialDoc,
        initialSelection: {
          anchor: initialState.selection.main.anchor,
          head: initialState.selection.main.head,
        },
        workState,
        iterStartWorkState: workState,
        iterStartSnap: initSnap,
        iterStartedAtLastLine: initSnap.atLastLine,
        iterHitLastLineBoundary: false,
        completedIterations: 0,
        stepIndex: 0,
        waitingExtension: false,
        seenFingerprints,
        seenDocLengths,
        searchQueryObj,
      };

      runner.runReplayLoop();
    },

    runReplayLoop() {
      const session = manager.macroReplaySession;
      if (!session || session.waitingExtension) {
        return;
      }

      const nowMs = () =>
        typeof performance !== "undefined" && typeof performance.now === "function"
          ? performance.now()
          : Date.now();
      const chunkStart = nowMs();
      let stepsInChunk = 0;

      while (manager.macroReplaySession === session) {
        if (session.stepIndex === 0) {
          session.iterStartWorkState = session.workState;
          session.iterStartSnap = createReplaySnapshot(session.workState, session.iterStartSnap);
          session.iterStartedAtLastLine = session.iterStartSnap.atLastLine;
          session.iterHitLastLineBoundary = false;
        }

        while (session.stepIndex < session.steps.length) {
          const step = session.steps[session.stepIndex];
          const outcome = runner.applyStepToVirtualState(
            session.workState,
            step,
            session.format,
            session.searchQueryObj
          );
          session.workState = outcome.state;
          if (outcome.hitLastLineBoundary) {
            session.iterHitLastLineBoundary = true;
          }
          if (outcome.sizeLimitExceeded) {
            session.workState = session.iterStartWorkState;
            runner.finishReplay("size_limit", "");
            return;
          }
          if (outcome.searchWrapped) {
            runner.finishReplay("search_wrapped", "");
            return;
          }
          if (outcome.needExtension) {
            session.waitingExtension = true;
            const main = session.workState.selection.main;
            const ev = {
              type: "macroReplayNeedExtension",
              replayId: session.replayId,
              extensionId: outcome.needExtension.extensionId,
              commandId: outcome.needExtension.commandId,
              body: session.workState.doc.toString(),
              anchor: main.anchor,
              head: main.head,
            };
            if (outcome.needExtension.params) {
              ev.params = outcome.needExtension.params;
            }
            manager.emit(ev);
            return;
          }
          session.stepIndex += 1;
          stepsInChunk += 1;
          if (stepsInChunk >= 64 && nowMs() - chunkStart >= 24) {
            runner.clearReplayChunkTimer();
            manager.macroReplayChunkTimer = setTimeout(() => {
              manager.macroReplayChunkTimer = 0;
              runner.runReplayLoop();
            }, 0);
            return;
          }
        }

        session.completedIterations += 1;
        session.stepIndex = 0;

        const nextSnap = createReplaySnapshot(session.workState, session.iterStartSnap);
        const decision = evaluateReplayContinuation(session.iterStartSnap, nextSnap, {
          mode: session.mode,
          targetCount: session.targetCount,
          completedIterations: session.completedIterations,
          maxIterations: MAX_MACRO_REPEAT_COUNT,
          startedAtLastLine: session.iterStartedAtLastLine,
          hitLastLineBoundary: session.iterHitLastLineBoundary,
          seenFingerprints: session.mode === "until_end" ? session.seenFingerprints : null,
          seenDocLengths: session.mode === "until_end" ? session.seenDocLengths : null,
        });
        if (decision.action === "stop") {
          runner.finishReplay(decision.reason, "");
          return;
        }

        if (nowMs() - chunkStart >= 24) {
          runner.clearReplayChunkTimer();
          manager.macroReplayChunkTimer = setTimeout(() => {
            manager.macroReplayChunkTimer = 0;
            runner.runReplayLoop();
          }, 0);
          return;
        }
      }
    },

    handleReplayExtResult(res) {
      const session = manager.macroReplaySession;
      if (!session || !session.waitingExtension || !res || res.replayId !== session.replayId) {
        return;
      }
      session.waitingExtension = false;

      if (!res.ok) {
        const errDetail = typeof res.error === "string" ? res.error : "";
        session.workState = session.iterStartWorkState;
        runner.finishReplay("extension_error", errDetail);
        return;
      }

      const nextBody = typeof res.nextBody === "string" ? res.nextBody : session.workState.doc.toString();
      if (runner.exceedsDocLimit(nextBody)) {
        session.workState = session.iterStartWorkState;
        runner.finishReplay("size_limit", "");
        return;
      }

      const prevMain = session.workState.selection.main;
      let anchor = prevMain.anchor;
      let head = prevMain.head;
      if (Array.isArray(res.selection) && res.selection.length === 2) {
        anchor = clampUtf16Boundary(nextBody, Number(res.selection[0]) || 0);
        head = clampUtf16Boundary(nextBody, Number(res.selection[1]) || 0);
      } else {
        anchor = clampUtf16Boundary(nextBody, anchor);
        head = clampUtf16Boundary(nextBody, head);
      }

      session.workState = runner.createWorkState(nextBody, { anchor, head }, session.format);
      session.stepIndex += 1;
      runner.runReplayLoop();
    },

    finishReplay(stopReason, errorDetail) {
      runner.clearReplayChunkTimer();
      const session = manager.macroReplaySession;
      if (!session) {
        return;
      }
      manager.macroReplaySession = null;

      let changed = false;
      let effectiveReason = stopReason;
      if (manager.view && manager.currentDocId === session.docId && !manager.currentReadOnly) {
        if (manager.view.state.doc.toString() !== session.initialDoc) {
          effectiveReason = "cancelled";
        } else {
          const finalText = session.workState.doc.toString();
          const minimalChange = computeMinimalDocChange(session.initialDoc, finalText);
          const finalMain = session.workState.selection.main;
          const finalSel = { anchor: finalMain.anchor, head: finalMain.head };
          if (minimalChange) {
            changed = true;
            manager.clearBodySyncTimer();
            manager.pendingCompositionSync = false;
            manager.view.dispatch({
              changes: minimalChange,
              selection: finalSel,
              scrollIntoView: true,
              annotations: [deps.isolateHistory.of("full"), deps.macroReplayAnnotation.of(true)],
            });
            manager.clearBodySyncTimer();
            manager.emitBodyFromState(manager.view.state);
          } else if (
            finalSel.anchor !== session.initialSelection.anchor ||
            finalSel.head !== session.initialSelection.head
          ) {
            manager.view.dispatch({
              selection: finalSel,
              scrollIntoView: true,
              annotations: [deps.macroReplayAnnotation.of(true)],
            });
          }
          manager.view.focus();
        }
      }

      manager.emit({
        type: "macroReplayFinished",
        payload: {
          replayId: session.replayId,
          slotId: session.slotId,
          completedIterations: session.completedIterations,
          stopReason: effectiveReason,
          error:
            effectiveReason === "cancelled"
              ? ""
              : typeof errorDetail === "string"
                ? errorDetail
                : "",
          changed,
        },
      });
    },

    cancelReplay(emitFinished) {
      runner.clearReplayChunkTimer();
      const session = manager.macroReplaySession;
      if (!session) {
        return;
      }
      manager.macroReplaySession = null;
      if (emitFinished) {
        manager.emit({
          type: "macroReplayFinished",
          payload: {
            replayId: session.replayId,
            slotId: session.slotId,
            completedIterations: session.completedIterations,
            stopReason: "cancelled",
            error: "",
            changed: false,
          },
        });
      }
    },
  };

  return runner;
}
