# App Store 심사 제출 메모 (1.0)

App Store Connect에 넣을 값과 답변을 한곳에 모았습니다. 영어 블록은 그대로 복사해서 붙이면 됩니다.

## 1. URL

| 칸 | 값 |
|---|---|
| 지원 URL | https://suhojayu4-afk.github.io/tsugiwa-metro/support.html |
| 개인정보처리방침 URL | https://suhojayu4-afk.github.io/tsugiwa-metro/privacy.html |
| 저작권 | 2026 Tsugiwa Metro |

## 2. 앱 개인정보 (App Privacy)

- "데이터를 수집하나요?" → **아니요, 이 앱에서 데이터를 수집하지 않습니다**.
- 근거: 위치는 휴대폰 안에서만 계산하고 밖으로 보내지 않습니다. 광고, 분석, 추적, 계정이 모두 없습니다. 결제는 Apple이 처리합니다.
- Apple 기준으로 "수집"은 기기 밖으로 전송하는 것을 뜻합니다.

## 3. 연령 등급 설문

| 항목 | 답 |
|---|---|
| 시뮬레이션 도박 (Simulated Gambling) | **드물게/경미하게 (Infrequent/Mild)**. 역 슬롯은 돈이 오가지 않는 슬롯 연출입니다. |
| 유료 무작위 아이템 (loot box) 질문이 있으면 | **아니요**. 슬롯은 탑승으로만 모으는 코인을 쓰고, 코인은 판매하지 않습니다. 상품도 돈으로 살 수 없는 소품뿐입니다. |
| 실제 돈을 거는 도박, 콘테스트 | 아니요 |
| 웹 접속 제한 없음 / 사용자 생성 콘텐츠 / 채팅 | 아니요 |
| 나머지 (폭력, 성적 내용, 약물 등) | 없음 |

## 4. 인앱 구입 (25개, 모두 비소모성)

- 첫 버전과 **함께 제출**해야 합니다. 버전 페이지의 "인앱 구입 및 구독" 칸에서 선택합니다.
- 항목마다 다음이 필요합니다.
  - 한국어·일본어 표시 이름
  - 설명
  - 심사용 스크린샷 1장 (상점 화면)
- **계절 한정 3종은 첫 심사에서 빼는 것을 권장합니다.**
  - 해당 상품: `scene.sakura`(3/15~4/30), `scene.hanabi`(7/15~8/31), `scene.xmas`(12/1~12/25)
  - 이유: 판매 기간이 아니면 앱 상점에 나오지 않습니다. 심사자가 앱 안에서 상품을 찾지 못하면 반려됩니다(2.1).
  - 각 시즌 전에 앱 업데이트와 함께 따로 제출하면 됩니다.
- 앱 안에는 구매 복원 버튼(MY역 → 「구매 복원」)이 이미 있습니다.

## 5. 심사 메모 (App Review Information → 메모) — 영어 그대로 붙여넣기

```
Thank you for reviewing Tsugiwa Metro.

WHAT IT DOES
A train-ride companion for Japan (Tokyo, Osaka, Fukuoka, Sapporo, Sendai, Tottori).
The user picks the station to get off at; during the ride the app follows the
phone's GPS along the route and alerts the user before the transfer or
destination stop, so they do not miss it.

HOW TO REVIEW OUTSIDE JAPAN
The alight alert needs the phone to actually move along a Japanese railway line,
so it cannot be triggered from outside Japan. A screen recording of a real ride
is here: [VIDEO_URL]
Everything else works anywhere, no login required:
- Route maps of six cities and live train service status (ODPT open data)
- Plan a trip: choose a line, a start station and a destination station
- Last-train / first-train alarms
- MY Station (room decoration), stamp book, share card

LOCATION
"While Using" permission only (we never ask for "Always"). Background location
runs only during a trip the user started, with the blue indicator shown, and
stops when the trip ends. Location is processed on the device and never sent
anywhere.

IN-APP PURCHASES
25 non-consumable items (station backgrounds and special trains) in
MY Station > Shop. "Restore Purchases" is on the same screen.

STATION SLOT
A free mini-game. It uses coins that are earned only by riding and cannot be
bought. Prizes are only small decorations that cannot be bought with money.
No real money is involved; odds are shown on the slot screen.

DATA
No account, no ads, no analytics, no tracking.
Train data: Public Transportation Open Data Center (ODPT), credited in
Settings > Data & Credits.
```

`[VIDEO_URL]`에는 실제 승차 중 하차 알림이 뜨는 화면 녹화 링크를 넣어 주세요. 비공개 YouTube나 Google Drive 공유 링크면 됩니다. 이 영상이 통과 가능성을 가장 크게 올립니다.

## 6. 빌드

- TestFlight 빌드 1, 2는 한국어 홈 화면 이름 변경(30884ce)과 슬롯 변경(7b84805) 전 빌드입니다. **새 빌드를 올려서 연결**해야 합니다.
- 암호화 질문은 Info.plist에 `ITSAppUsesNonExemptEncryption = false`가 들어 있어서 자동으로 처리됩니다.
