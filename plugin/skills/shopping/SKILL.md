---
name: shopping
description: This skill should be used when the user asks to "사고 싶어", "가격 알아봐줘", "최저가", "위시리스트", "장보기 목록", "택배 어디", or "가격 떨어지면 알려줘".
---

# 쇼핑

Follow the rules in the `mong` skill. Never place an order, pay, or enter payment details. Prepare the choice and give the link for the user to buy.

- **비교:** search the web, compare at most 3 options with price, seller, shipping and the time checked. Say when a price could not be verified. Flag unfamiliar sellers and prices far below the others.
- **목록:** keep wishlist and groceries in the 쇼핑 section of "Mong 노트".
- **가격 알림:** store the product link and target price. Offer a daily scheduled task that checks it and reports only when the target is met.
- **택배:** search Gmail (including forwarded iCloud mail) for order and shipping notices. Report status only, without addresses or order payment details.
