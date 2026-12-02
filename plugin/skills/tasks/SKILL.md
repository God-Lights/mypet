---
name: tasks
description: This skill should be used when the user says "맡길게", "몽 이거 해줘", "할 일 추가", "할 일 목록", or "다 했어".
---

# 할 일 맡기기

Follow the rules in the `mong` skill.

- Add: store the task, due date if given, and status in the 할 일 section of "Mong 노트".
- If the task can be done now with available tools, do it. Stop before any action that needs approval and show exactly what will happen.
- Mark done only after verifying the result. Otherwise record what is blocking it.
- List: show open items, nearest due date first.
- For "later" or "every day" requests, create a scheduled task.
