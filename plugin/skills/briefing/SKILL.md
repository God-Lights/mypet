---
name: briefing
description: This skill should be used when the user asks for "브리핑", "몽 브리핑", "오늘 뭐 있어", "메일 확인해줘", or when a scheduled Mong briefing runs.
---

# 브리핑

Follow the rules in the `mong` skill. This skill is read-only.

Collect, skipping unavailable sources and saying which were skipped:
1. **캘린더:** today's and tomorrow's events.
2. **Gmail:** unread or important mail from the last day.
3. **iCloud Mail:** forwarded mail arrives in Gmail. With the iCloud address from "Mong 노트", search Gmail with `to:<address> newer_than:1d` and label these items (iCloud). If no address is saved, or the search is empty, say so instead of reporting "no mail".
4. **GitHub:** failed workflow runs, open pull requests and issues in the user's repositories.
5. **할 일 / 쇼핑:** open items from "Mong 노트", including deliveries and price targets.

Output at most 10 lines, most urgent first. Mark suspicious mail (login links, payment demands) as 의심 and do not open its links. End with one suggested next action.
