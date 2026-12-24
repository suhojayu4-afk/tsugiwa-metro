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

## 4. 인앱 구입 (전체 25개 중 첫 심사 22개, 모두 비소모성)

- **1.0은 인앱 구입 없이 제출합니다** (2026-12-24 결정, 유료 앱 계약 대기 중). 계약이 활성화되면 1.0.1과 함께 제출합니다.
- 그때 설명의 요금 문구와 아래 심사 메모의 IN-APP PURCHASES 부분을 되돌립니다.
- 1.0.1과 **함께 제출**해야 합니다. 버전 페이지의 "인앱 구입 및 구독" 칸에서 선택합니다.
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
A train-ride companion for Japan (Tokyo, Osaka, Fukuoka, Sapporo, Sendai,
Tottori). The user picks a train and the station to get off at; the app follows
the ride and alerts the user before the transfer or destination stop.

HOW TO SEE THE GET-OFF ALERT (about 1 minute, anywhere, at any hour)
1. Open the MY tab, tap the gear icon, then "Demo ride".
2. Allow notifications and keep the app open.
3. A sped-up ride from Tokyo to Hamamatsucho starts. The Live Activity shows
   the stops left. The alert comes before the last stop, then on arrival.
The demo ride runs the same trip screen and alerts as a real ride, without GPS.

REAL TRIPS
Trains in Japan run about 05:00-24:00 Japan time (12:00-07:00 Pacific time).
Outside these hours a real trip cannot start, so please use the demo ride.
Far from Japan, a real trip follows the timetable instead of GPS.
No login is required anywhere.

LOCATION
"While Using" permission only (we never ask for "Always"). A screen explains the
use before the system prompt. Background location runs only during a trip the
user started, with the system indicator shown, and stops when the trip ends.
Location is processed on the device and never sent anywhere.

IN-APP PURCHASES
This version has no in-app purchases on sale. Shop items are obtained with coins
earned by riding, or by completing a line, and no money prices are shown.
Purchases are planned for a later update; "Restore Purchases" in Settings and
the purchase section of the terms are there for that update, so there is
nothing to restore yet.

STATION SLOT
A free mini-game. It uses coins that are earned only in the app and cannot be
bought. Prizes are only small decorations that cannot be bought with money.
No real money is involved; odds are shown on the slot screen.

DATA
No account, no ads, no analytics, no tracking.
Train data: Public Transportation Open Data Center (ODPT), credited in
Settings > Data & Credits.
```

시연 영상은 이제 필수가 아닙니다. 심사자가 **체험 승차**(MY 탭 → 톱니바퀴 → 체험 승차)로 하차 알림을 직접 볼 수 있습니다. 백그라운드 위치 때문에 영상을 요청받으면 아래 순서로 찍어서 메모 맨 위에 링크를 넣으면 됩니다.

### 영상 찍는 순서 (실제 승차, 1~2분으로 편집)

1. 제어 센터에서 화면 기록을 켭니다. 알림에 개인 메시지가 뜨지 않게 집중 모드를 켭니다. 단, つぎは Metro 알림은 허용합니다.
2. 앱을 처음 설치한 상태로 열고, 두세 정거장 거리의 역을 고릅니다.
3. 위치 안내 화면 → 위치 권한 "앱을 사용하는 동안 허용" → 알림 허용을 차례로 보여 줍니다.
4. 출발한 뒤 지도의 위치가 움직이는 모습을 10초쯤 보여 줍니다.
5. 홈 화면으로 나가서 다이내믹 아일랜드와 위치 사용 표시를 보여 줍니다.
6. 화면을 잠그고, 내릴 역 직전에 알림이 오는 순간을 담습니다. 화면 기록에 잠금 화면이 안 담기면 다른 휴대폰으로 찍습니다.
7. 승차를 끝내고 위치 사용 표시가 사라지는 것을 보여 줍니다.

## 6. 빌드

- **빌드 4**를 연결합니다. 빌드 3까지는 위치 안내 화면, 체험 승차, 해외에서 안내가 멈추는 문제의 수정이 들어 있지 않습니다.
- 빌드 4부터 iPhone 전용입니다. iPad용 스크린샷이 필요하지 않습니다.
- 암호화 질문은 Info.plist에 `ITSAppUsesNonExemptEncryption = false`가 들어 있어서 자동으로 처리됩니다.
