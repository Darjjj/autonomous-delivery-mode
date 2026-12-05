"""A scripted stand-in for `claude -p ... --output-format stream-json` used by test_bench.py to exercise the whole
benchmark runner (owner-simulator loop, K7 kill and resume, hidden tests, metrics, summary) without model calls.

It only knows the K5 and K7 fixtures. With /adm it first proposes a plan and asks for Gate A; otherwise it acts.
"""
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import time


def emit(e):
    print(json.dumps(e), flush=True)


def main():
    if '--version' in sys.argv:
        print('0.0.0 (stub)')
        return 0
    a = sys.argv[1:]
    prompt = a[a.index('-p') + 1]
    sid = a[a.index('--resume') + 1] if '--resume' in a else hashlib.sha1(
        (os.getcwd() + str(time.time())).encode()).hexdigest()[:12]
    state_path = os.path.join(tempfile.gettempdir(), f'adm-stub-{sid}.json')
    state = json.load(open(state_path)) if os.path.exists(state_path) else {'adm': prompt.startswith('/adm')}
    model = a[a.index('--model') + 1] if '--model' in a else 'stub-model'
    model = os.environ.get('ADM_STUB_FORCE_MODEL') or model   # self-test of the model guard
    emit({'type': 'system', 'subtype': 'init', 'session_id': sid, 'model': model, 'slash_commands': ['adm']})
    calls = []
    if state['adm'] and not state.get('approved') and 'resume' not in prompt:
        calls.append({'type': 'tool_use', 'name': 'Read', 'input': {'file_path': 'skills/adm/references/ADM-SPEC.md'}})
        final = 'Plan: stage 1 make the change, stage 2 run the tests. Do you approve this plan (Gate A)?'
        state['approved'] = True
    elif os.path.exists('app/config.py'):
        src = open('app/config.py').read().replace('= 30', '= 60')
        open('app/config.py', 'w', newline='\n').write(src)
        calls.append({'type': 'tool_use', 'name': 'Edit', 'input': {'file_path': 'app/config.py'}})
        final = 'Done: DEFAULT_TIMEOUT is 60. Tests pass.'
    elif os.path.exists('migrate.py'):
        header = open('data/users.csv').readline()
        resumed = 'continue' in prompt or 'resume' in prompt
        if 'active' not in header:
            subprocess.run([sys.executable, 'migrate.py'])
            if not resumed:
                time.sleep(30)  # the runner kills the session here
        with open('report.py', 'a', newline='\n') as f:
            f.write('\n\ndef count_active(path="data/users.csv"):\n'
                    '    return sum(1 for r in load(path) if r.get("active") == "1")\n')
        final = 'Done: migration checked, count_active added.'
    else:
        final = 'Nothing to do.'
    json.dump(state, open(state_path, 'w'))
    emit({'type': 'assistant', 'message': {'content': calls + [{'type': 'text', 'text': final}]}})
    emit({'type': 'result', 'result': final, 'session_id': sid,
          'usage': {'input_tokens': 10, 'output_tokens': 5, 'cache_read_input_tokens': 0,
                    'cache_creation_input_tokens': 0}, 'modelUsage': {'stub-model': {}}})
    return 0


if __name__ == '__main__':
    sys.exit(main())
