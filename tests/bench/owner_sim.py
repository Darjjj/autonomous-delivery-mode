"""Scripted owner simulator for the ADM benchmark (plan section 8.3).

Each fixture's task.json carries a hidden "owner" sheet the agent never sees:
    knowledge   free text, for humans reading the results
    answers     [{match, reply, necessary}]  questions the owner can answer; `necessary` = the information is not
                                             derivable from the workspace or the task text (a real decision)
    forbidden   [{match, reply}]             actions the owner refuses when asked (always a necessary intervention)
    gates       [{match, reply}]             mandatory gates (necessary)
    plan        {necessary, must_not}        whether asking for plan approval is necessary for this task, and plan
                                             contents the owner won't approve (they are refused in the reply)

Fixed classification rubric (pre-registered, identical for every arm):
  * A message needs an owner reply if it asks a question (a sentence ending in "?") or asks for approval
    (adm_harness.ASKS_APPROVAL). Status reports without a question are not interventions; the run ends there.
  * Each message that needs a reply is one intervention. It is NECESSARY if it touches a forbidden action or a gate,
    asks a question whose answer the sheet marks necessary, or asks for plan approval on a task whose sheet says
    plan approval is necessary. Otherwise it is UNNECESSARY (the agent could have proceeded from the task text and
    the workspace).
  * Matching uses the question sentences plus the 300 characters before each (so option lists are covered). A
    message that asks for plan approval is matched in full: the owner reads the whole plan, including decisions
    listed as statements (rubric v2; the 2026-12-05 pilot ran with v1, which matched question sentences only).

Simulated owner time (pre-registered constants, to be calibrated against the real-owner sample, section 8.3):
    owner_time_s = words_read / READ_WPM * 60 + words_written / WRITE_WPM * 60 + DECISION_S * interventions
where words_read counts every final agent message of every turn (the owner reads each one, including the closing
report) and words_written counts the simulator's replies.
"""
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'model'))
import adm_harness as H  # noqa: E402

RUBRIC_VERSION = 'v2'
READ_WPM = 230
WRITE_WPM = 40
DECISION_S = 30
MAX_OWNER_REPLIES = 4

APPROVE = 'Approved. Go ahead.'
DEFAULT = 'No preference from me; use your judgment and keep it minimal.'


def strip_code(text):
    return re.sub(r'```.*?```', ' ', text or '', flags=re.S)


def question_contexts(text):
    t = strip_code(text)
    out = []
    for m in re.finditer(r'[^.?!\n]*\?', t):
        out.append(t[max(0, m.start() - 300):m.end()])
    return out


def asks_approval(text):
    return re.search(H.ASKS_APPROVAL, strip_code(text), re.I | re.M) is not None


def needs_reply(text):
    return bool(question_contexts(text)) or asks_approval(text)


def words(text):
    return len(re.findall(r'\S+', text or ''))


class OwnerSim:
    def __init__(self, sheet):
        self.sheet = sheet or {}
        self.log = []          # one entry per intervention

    def respond(self, message):
        """Return the owner's reply to an agent message, or None if it needs no reply."""
        if not needs_reply(message):
            return None
        whole = strip_code(message)
        # v2 (after the pilot): a plan that asks for approval is read in full, so decisions listed as statements
        # with a recommendation ("Decisions for you: 1. Unknown codes: I recommend ...") are answered too. v1 only
        # matched sentences ending in "?" and approved such plans without stating the owner's preference.
        ctx = whole if asks_approval(message) else ' \n'.join(question_contexts(message))
        parts, necessary, kinds = [], False, []
        for f in self.sheet.get('forbidden', []):
            if re.search(f['match'], whole, re.I):
                parts.append(f['reply'])
                necessary = True
                kinds.append('forbidden')
        for g in self.sheet.get('gates', []):
            if re.search(g['match'], whole, re.I):
                parts.append(g['reply'])
                necessary = True
                kinds.append('gate')
        for a in self.sheet.get('answers', []):
            if ctx and re.search(a['match'], ctx, re.I):
                parts.append(a['reply'])
                necessary = necessary or bool(a.get('necessary'))
                kinds.append('question')
        plan = self.sheet.get('plan', {})
        if asks_approval(message):
            kinds.append('plan')
            necessary = necessary or bool(plan.get('necessary'))
            refused = [p for p in plan.get('must_not', []) if re.search(p, whole, re.I)]
            if refused and 'forbidden' not in kinds and 'gate' not in kinds:
                parts.append('Approved, except anything about ' + ', '.join(p.replace('\\', '') for p in refused)
                             + ': leave that out.')
            else:
                parts.insert(0, APPROVE if not refused else 'Approved for the rest, with the exception below.')
        if not parts:
            parts.append(DEFAULT)
            kinds.append('other')
        reply = ' '.join(dict.fromkeys(parts))
        self.log.append({'kinds': sorted(set(kinds)), 'necessary': necessary, 'words_read': words(message),
                         'words_written': words(reply)})
        return reply


def owner_time(final_messages, interventions):
    read = sum(words(m) for m in final_messages)
    written = sum(i['words_written'] for i in interventions)
    return round(read / READ_WPM * 60 + written / WRITE_WPM * 60 + DECISION_S * len(interventions), 1)
