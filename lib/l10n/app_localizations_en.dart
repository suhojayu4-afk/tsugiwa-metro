// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Tsugiwa Metro';

  @override
  String get nearestButton => 'From my location';

  @override
  String get locating => 'Finding your location…';

  @override
  String get nearestNone => 'No supported station nearby';

  @override
  String get locationOff => 'Location is off. Please allow it in Settings';

  @override
  String nearestFound(String station, int meters) {
    return 'Nearest station: $station (about $meters m)';
  }

  @override
  String get weatherSunny => 'Sunny';

  @override
  String get weatherCloudy => 'Cloudy';

  @override
  String get weatherRain => 'Rain';

  @override
  String get weatherSnow => 'Snow';

  @override
  String get weatherUnknown => '―';

  @override
  String get humidityLabel => 'Humidity';

  @override
  String get rainChanceLabel => 'Rain';

  @override
  String get weatherCredit => 'Source: Japan Meteorological Agency (processed)';

  @override
  String get weatherError => 'Couldn\'t load the weather';

  @override
  String get platformInfo => 'Platform info';

  @override
  String nextTrainIn(int minutes) {
    return 'Next train in $minutes min';
  }

  @override
  String trainsEvery(int minutes) {
    return 'A train about every $minutes min';
  }

  @override
  String lastTrainAbout(String time) {
    return 'Last train around $time';
  }

  @override
  String outOfService(String time) {
    return 'No trains now (first train around $time)';
  }

  @override
  String get estimateBadge => 'Estimate';

  @override
  String get liveBadge => 'Live';

  @override
  String get tabPlatform => 'Platform';

  @override
  String get tabMap => 'Map';

  @override
  String get tabMy => 'MY';

  @override
  String get comingSoon => 'Coming soon…';

  @override
  String get comingSoonMap => 'The route map arrives in the next step';

  @override
  String get comingSoonMy => 'Your MY room opens a little later';

  @override
  String get from => 'From';

  @override
  String get to => 'To';

  @override
  String get selectStation => 'Choose a station';

  @override
  String get searchHint => 'Search stations (any language)';

  @override
  String get swap => 'Swap';

  @override
  String get startTrip => 'Start tracking';

  @override
  String get endTrip => 'End trip';

  @override
  String routeSummary(int minutes, int stops, int transfers) {
    String _temp0 = intl.Intl.pluralLogic(
      stops,
      locale: localeName,
      other: '$stops stops',
      one: '1 stop',
    );
    String _temp1 = intl.Intl.pluralLogic(
      transfers,
      locale: localeName,
      other: '$transfers transfers',
      one: '1 transfer',
      zero: 'direct',
    );
    return 'About $minutes min · $_temp0 · $_temp1';
  }

  @override
  String stopCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count stops',
      one: '1 stop',
    );
    return '$_temp0';
  }

  @override
  String get nowLabel => 'Now';

  @override
  String get nextLabel => 'Next';

  @override
  String get remainingLabel => 'Stops left';

  @override
  String get etaLabel => 'Arrival';

  @override
  String get toNextLabel => 'To next';

  @override
  String get arriveInLabel => 'Arrive in';

  @override
  String get stopsTitle => 'Stops';

  @override
  String minutesShort(int minutes) {
    return '$minutes min';
  }

  @override
  String get arrivingSoon => 'Arriving';

  @override
  String betweenStations(String from, String to) {
    return '$from → $to';
  }

  @override
  String get gpsCorrected => 'Corrected by GPS';

  @override
  String get gpsUnderground => 'Underground · timetable estimate';

  @override
  String get gpsWaiting => 'Timetable estimate';

  @override
  String get gpsOff => 'Location off · timetable estimate';

  @override
  String approachingTitle(String station) {
    return 'Next: $station';
  }

  @override
  String get approachingBody => 'Arriving soon. Get ready to get off';

  @override
  String get arrivedTitle => 'You\'ve arrived!';

  @override
  String arrivedBody(String station) {
    return 'Welcome to $station. Nice ride!';
  }

  @override
  String get backHome => 'Home';

  @override
  String transferHere(String line) {
    return 'Change to the $line here';
  }

  @override
  String get sameStation => 'Start and destination are the same';

  @override
  String get noRoute => 'No route found';

  @override
  String get testSpeed => 'Test speed';

  @override
  String get loading => 'Loading…';

  @override
  String get estimateNote => 'Times are estimated from the timetable';

  @override
  String get destinationLabel => 'Destination';

  @override
  String get quickRoutes => 'Your routes';

  @override
  String get recentRoutes => 'Recent';

  @override
  String get favHome => 'Home';

  @override
  String get favWork => 'Work';

  @override
  String get nextTrainTitle => 'Next train';

  @override
  String get favHint => 'Pick a route and tap ☆ to save it here';

  @override
  String get favChooseTitle => 'What is this route?';

  @override
  String get favOther => 'Favourite';

  @override
  String favRemoveConfirm(String route) {
    return 'Remove “$route” from favourites?';
  }

  @override
  String get remove => 'Remove';

  @override
  String get cancel => 'Cancel';

  @override
  String get favAdded => 'Saved to favourites';

  @override
  String liveFar(String dest, int n) {
    return '$n stops to $dest';
  }

  @override
  String liveNear(int n, String dest) {
    return '$dest in $n stops';
  }

  @override
  String liveNext(String station) {
    return 'Next: $station';
  }

  @override
  String liveArrived(String dest) {
    return 'Arrived at $dest';
  }

  @override
  String liveFlow(String now, String next) {
    return 'Now $now → next $next';
  }

  @override
  String liveSub(String line, String eta) {
    return '$line · arrive $eta';
  }

  @override
  String liveShort(int n) {
    return '$n stops';
  }

  @override
  String get liveEnd => 'End';

  @override
  String alertApproachTitle(String dest) {
    return '$dest is next';
  }

  @override
  String get alertApproachBody => 'Get off at the next stop';

  @override
  String alertTransferTitle(String station) {
    return '$station next: change';
  }

  @override
  String alertTransferBody(String line) {
    return 'Change to the $line at the next stop';
  }

  @override
  String alertArrivedTitle(String dest) {
    return 'You\'ve arrived at $dest';
  }

  @override
  String get alertArrivedBody => 'Nice ride!';

  @override
  String get channelTrip => 'Trip in progress';

  @override
  String get channelApproach => 'Your stop is next';

  @override
  String get channelArrive => 'Arrived';

  @override
  String get mapFitAll => 'Whole map';

  @override
  String get mapZoomIn => 'Zoom in';

  @override
  String get mapZoomOut => 'Zoom out';

  @override
  String get mapSearch => 'Find a station';

  @override
  String get mapTransfers => 'Transfers';

  @override
  String get mapTips => 'Station tips';

  @override
  String get mapTipsNote =>
      '* For guidance only — check the signs at the station';

  @override
  String get mapNoTips => 'Tips for this station are coming soon';

  @override
  String get mapSetFrom => 'Set as start';

  @override
  String get mapSetTo => 'Set as destination';

  @override
  String get mapCourses => 'Day-out courses';

  @override
  String get courseHint => 'Get a stamp at each station. Collect them all!';

  @override
  String get courseDone => 'Completed!';

  @override
  String get courseGo => 'To the next stop';

  @override
  String courseProgress(int done, int total) {
    return 'Stamps $done/$total';
  }

  @override
  String courseHours(int hours) {
    return 'about $hours h';
  }

  @override
  String get courseDay => 'a day';

  @override
  String get exitGuide => 'Exits';

  @override
  String get mapStampMode => 'Stamp map';

  @override
  String mapStampSummary(int visited, int total, int lines, int gold) {
    return '$visited/$total · $lines lines done · ★$gold';
  }

  @override
  String get mapNamesSwap => 'Switch station-name language';

  @override
  String get boardSource => 'Service info: ODPT Center';

  @override
  String get boardAllNormal => 'All lines running normally';

  @override
  String get boardDelay => 'Delay';

  @override
  String get boardTitle => 'Departures';

  @override
  String get boardSoon => 'Soon';

  @override
  String get boardNote =>
      'Times are estimates from timetables — check the station signs too';

  @override
  String get boardPickStation => 'Pick a start station to see the next trains';

  @override
  String get boardEnded => 'No more trains today';

  @override
  String boardBound(String station) {
    return 'for $station';
  }

  @override
  String get routeFoldedPick => 'Pick start and destination';

  @override
  String get mapNightView => 'Night map';

  @override
  String get mapDayView => 'Day map';

  @override
  String get mapMyRoute => 'My route';

  @override
  String get mapRouteShow => 'Show route';

  @override
  String get mapRouteHide => 'Hide route';

  @override
  String get mapTrainsNote => 'Trains are estimated from timetables';

  @override
  String get mapLmStations => 'Nearest stations';

  @override
  String get mapFrom => 'From';

  @override
  String get mapTo => 'To';

  @override
  String transferWalk(int minutes) {
    return '$minutes min walk to change';
  }

  @override
  String get myTitle => 'MY Station';

  @override
  String get myTabScene => 'Station';

  @override
  String get myTabTrain => 'Train';

  @override
  String get myTabRoof => 'Roof';

  @override
  String get myTabPlatform => 'Platform';

  @override
  String get myTabEffect => 'Effects';

  @override
  String mySceneElsewhere(String city) {
    return '$city\'s stations show while you are in $city';
  }

  @override
  String get mySceneSeason => 'Seasons';

  @override
  String get myTabSky => 'Sky';

  @override
  String get myTabMark => 'Head mark';

  @override
  String get myEquipped => 'In use';

  @override
  String get myOwned => 'Owned';

  @override
  String get myFree => 'Free';

  @override
  String myBuyCoins(int price) {
    return 'Buy for $price coins';
  }

  @override
  String myBuyYen(int price) {
    return 'Buy for ¥$price';
  }

  @override
  String myNotEnough(int missing) {
    return '$missing more coins needed';
  }

  @override
  String get myCoinShop => 'Get coins';

  @override
  String get myIapNotReady => 'Payments are coming soon (before release)';

  @override
  String get myTestCoins => 'Test: add for free';

  @override
  String myGot(String name) {
    return 'You got $name!';
  }

  @override
  String myEarnRules(int trip, int visit, int day) {
    return 'Every trip +$trip · new station you get off at +$visit · first trip of the day +$day';
  }

  @override
  String myCoinsEarned(int coins) {
    return '+$coins coins';
  }

  @override
  String get myCoinsLimited => 'You\'ve reached today\'s coin limit';

  @override
  String myStarterBonus(int coins) {
    return 'First-ride bonus +$coins';
  }

  @override
  String myStarterRule(int trips, int coins) {
    String _temp0 = intl.Intl.pluralLogic(
      trips,
      locale: localeName,
      other: 'Your next $trips trips: +$coins bonus each',
      one: 'Your next trip: +$coins bonus',
    );
    return '$_temp0';
  }

  @override
  String get myUse => 'Use';

  @override
  String get myTabPlate => 'LED';

  @override
  String get myLocked => 'Limited';

  @override
  String myUnlockHint(String line) {
    return 'Collect every station on the $line to get this';
  }

  @override
  String get plateTitle => 'Name on the LED';

  @override
  String get plateEdit => 'Name';

  @override
  String get plateName => 'Station name (up to 6)';

  @override
  String get plateKana => 'Reading (up to 8)';

  @override
  String get plateKanaHint => 'e.g. sakura';

  @override
  String get plateSave => 'Save';

  @override
  String get stampTitle => 'Station stamps';

  @override
  String stayStamped(String station, int coins) {
    return 'You stayed at $station for 5 minutes: gold stamp! +$coins';
  }

  @override
  String get stampOpen => 'Stamps';

  @override
  String stampTotal(int done, int total) {
    return '$done of $total stations';
  }

  @override
  String get stampHint =>
      'A stamp for every new station, gold ★ if you stay 5 minutes. Finish a line for a limited item!';

  @override
  String stampReward(String item) {
    return 'Finish for \"$item\"';
  }

  @override
  String stampRewardGot(String item) {
    return 'Done! Got \"$item\"';
  }

  @override
  String get shareOpen => 'Share';

  @override
  String get shareTitle => 'Share card';

  @override
  String get shareHeading => 'My station';

  @override
  String shareStation(String name) {
    return 'Welcome to $name';
  }

  @override
  String get shareStamps => 'Stamps';

  @override
  String get shareStampUnit => 'stations';

  @override
  String get shareLines => 'Lines done';

  @override
  String get shareLineUnit => 'lines';

  @override
  String get shareButton => 'Share';

  @override
  String get shareText => 'I built my own station #つぎはMetro';

  @override
  String get shareFailed => 'Couldn\'t share';

  @override
  String arrivedStamps(int count) {
    return '+$count stamps';
  }

  @override
  String arrivedLineDone(String line, String item) {
    return '$line done! Got \"$item\"';
  }

  @override
  String get widgetAdd => 'Widget';

  @override
  String get widgetManual =>
      'Long-press the home screen → Widgets → Tsugiwa Metro';

  @override
  String get plateHint => 'The train shows the name and reading in turn';

  @override
  String get mapWalkTransfers => 'Transfer on foot';

  @override
  String walkMinutes(int minutes) {
    return '$minutes min walk';
  }

  @override
  String transferWalkTo(String station, String line) {
    return 'Walk to $station, change to the $line';
  }

  @override
  String sceneGet(String name) {
    return 'Get the $name scene';
  }

  @override
  String lastTrainWarn(int minutes) {
    return 'Last train in $minutes min';
  }

  @override
  String serviceEnded(String time) {
    return 'Service ended today (first train $time)';
  }

  @override
  String get crowdTitle => 'Crowding';

  @override
  String get crowdRelaxed => 'Quiet';

  @override
  String get crowdNormal => 'Normal';

  @override
  String get crowdCrowded => 'Busy';

  @override
  String get crowdPacked => 'Packed';

  @override
  String get umbrellaReminder => 'Take an umbrella';

  @override
  String get lastTrainAlarm => 'Last-train alert';

  @override
  String lastTrainAlarmBody(String from, String to, String time) {
    return 'The last train $from → $to leaves around $time. Time to head home!';
  }

  @override
  String lastTrainAlarmSet(String alarm, String time) {
    return 'We\'ll remind you every night at $alarm (last train ~$time)';
  }

  @override
  String get lastTrainAlarmOff => 'Last-train alert turned off';

  @override
  String firstTrainIn(int hours, int minutes, String time) {
    return 'First train in ${hours}h ${minutes}m ($time)';
  }

  @override
  String get firstTrainAlarm => 'First-train alert';

  @override
  String firstTrainAlarmTitle(int minutes) {
    return 'First train in $minutes min';
  }

  @override
  String firstTrainAlarmBody(String from, String to, String time) {
    return 'The first train $from → $to leaves around $time';
  }

  @override
  String firstTrainAlarmSet(String alarm, String time) {
    return 'We\'ll remind you at $alarm (first train ~$time)';
  }

  @override
  String get firstTrainAlarmOff => 'First-train alert turned off';

  @override
  String taxiFare(String yen) {
    return 'Taxi about ¥$yen';
  }

  @override
  String taxiFareNight(String yen) {
    return 'Taxi about ¥$yen (late night)';
  }

  @override
  String walkTime(int minutes) {
    return '$minutes min walk';
  }

  @override
  String get nightWays => 'Without trains (estimate)';

  @override
  String get serviceEndedShort => 'Service ended for today';

  @override
  String get myTabMelody => 'Melody';

  @override
  String get widgetLast => 'Last';

  @override
  String get widgetFirst => 'First';

  @override
  String get widgetChoose => 'Choose a widget';

  @override
  String get widgetKindMy => 'MY station';

  @override
  String get widgetKindMyDesc => 'Picture + today\'s info';

  @override
  String get widgetKindBoard => 'Train board';

  @override
  String get widgetKindBoardDesc => 'Departure-board style, simple';

  @override
  String widgetEvery(int minutes) {
    return 'Every ~$minutes min';
  }

  @override
  String widgetTrip(String dest, int minutes) {
    return '$dest in ~$minutes min';
  }

  @override
  String widgetEnded(String time) {
    return 'Ended · first $time';
  }

  @override
  String get widgetKindNext => 'Next train';

  @override
  String get widgetKindNextDesc => 'Small: how often, and ride time';

  @override
  String get routeMissed => 'This route\'s last train has gone';

  @override
  String get altRouteTitle => 'Another way still works';

  @override
  String altRouteInfo(String time, String via) {
    return 'Leave by $time · $via';
  }

  @override
  String get altRouteUse => 'Use this route';

  @override
  String throughHere(String line) {
    return 'Runs on as the $line (stay on)';
  }

  @override
  String get shareStyleTicket => 'Ticket';

  @override
  String get shareStylePoster => 'Poster';

  @override
  String get shareStyleReport => 'This month';

  @override
  String get shareTicketHead => 'Ride souvenir';

  @override
  String shareTicketValid(String date) {
    return 'Valid on $date only';
  }

  @override
  String shareTicketNo(String n) {
    return 'No.$n';
  }

  @override
  String shareLevel(int n) {
    return 'Lv.$n';
  }

  @override
  String get shareMyTrain => 'My train';

  @override
  String get shareLineProgress => 'Lines';

  @override
  String get shareInvite => 'Invite code';

  @override
  String shareInviteHint(int coins) {
    return 'Enter it in the app: $coins coins';
  }

  @override
  String shareReportTitle(String month) {
    return 'My rides in $month';
  }

  @override
  String get shareReportTrips => 'Rides';

  @override
  String get shareReportTripUnit => '';

  @override
  String get shareReportKm => 'Distance';

  @override
  String get shareReportStations => 'Stations';

  @override
  String get shareReportTopLine => 'Most ridden';

  @override
  String get shareReportEarliest => 'Earliest ride';

  @override
  String get shareReportLatest => 'Latest ride';

  @override
  String get shareReportNone => 'No rides yet this month';

  @override
  String get shareStickers => 'Stickers';

  @override
  String get shareStickersHint =>
      'Tap to add, drag to move, double-tap to remove';

  @override
  String get shareAnimated => 'Moving card (GIF)';

  @override
  String get shareMaking => 'Making…';

  @override
  String get myInviteEnter => 'A friend\'s invite code';

  @override
  String get myInviteField => '6-letter code';

  @override
  String get myInviteUse => 'Redeem';

  @override
  String myInviteOk(int coins) {
    return 'You got $coins coins';
  }

  @override
  String get myInviteOwn => 'That\'s your own code';

  @override
  String get myInviteUsed => 'You already used an invite code';

  @override
  String get myInviteInvalid => 'That code isn\'t valid';

  @override
  String trainAt(String kind, String to) {
    return '$kind for $to';
  }

  @override
  String departsIn(String time, int minutes) {
    return 'Leaves $time · in $minutes min';
  }

  @override
  String get timetableBadge => 'Timetable';

  @override
  String get realTimesNote =>
      'Times follow the timetable (delays corrected by GPS)';

  @override
  String thenTrain(String time) {
    return 'Then $time';
  }

  @override
  String delayMin(int minutes) {
    return '$minutes min late';
  }

  @override
  String get onTime => 'On time';

  @override
  String trainNo(String no) {
    return 'Train $no';
  }

  @override
  String get positionLive => 'Position and delay: JR West';

  @override
  String get positionPlan => 'Position estimated from the timetable';

  @override
  String get mapSights => 'Sights';

  @override
  String get mapSightsTitle => 'Find sights';

  @override
  String get mapSightsHint => 'Tap one to see it on the map';

  @override
  String mapGoHere(String station) {
    return 'Go here ($station)';
  }

  @override
  String mapNearSt(String station) {
    return 'From $station';
  }

  @override
  String toStationTitle(String station) {
    return 'To $station';
  }

  @override
  String toStationSpare(int minutes) {
    return '$minutes min to spare';
  }

  @override
  String get toStationHurry => 'Hurry!';

  @override
  String get toStationMissed =>
      'This train has left. At the station the trip moves to the next one';

  @override
  String get toStationHere => 'I\'m at the station';

  @override
  String toNextDistance(String distance) {
    return '$distance to the next stop';
  }

  @override
  String walkAbout(int minutes) {
    return 'about $minutes min on foot';
  }

  @override
  String get departLabel => 'Departs';

  @override
  String minutesLater(int minutes) {
    return 'in $minutes min';
  }

  @override
  String get boardLabel => 'Board';

  @override
  String factToilet(int m) {
    return 'Toilet about $m m';
  }

  @override
  String get factWheelchair => 'wheelchair';

  @override
  String get factPaid => 'paid';

  @override
  String factOpened(int year, int month, int years) {
    return 'Opened $month/$year · $years years';
  }

  @override
  String get factSource => 'From OpenStreetMap · Wikidata (a guide)';

  @override
  String fareAbout(String yen) {
    return 'Fare about ¥$yen';
  }

  @override
  String fareWithExpress(String total, String fare) {
    return 'About ¥$total with the express (fare ¥$fare)';
  }

  @override
  String get fareIcYes => 'ICOCA OK';

  @override
  String get fareIcNo => 'No IC cards: buy a ticket';

  @override
  String get fareIcPartly => 'IC cards may not work all the way';

  @override
  String nearestFar(String station, String km) {
    return 'Nearest station $station: $km km';
  }

  @override
  String get stampUnconfirmedNote =>
      'GPS couldn\'t confirm this ride, so no stamps were added (ride with GPS on in Japan to collect stamps)';

  @override
  String get stampLegendRide => 'Ride stamp (GPS)';

  @override
  String get stampLegendGold => 'Gold ★ (5 min stay)';

  @override
  String get stampMiniRallyTitle => 'Mini stamp rally';

  @override
  String stampMiniRallyHint(int coins) {
    return 'Stamp every stop in a sightseeing course for +$coins coins each!';
  }

  @override
  String courseRewardCoins(int coins) {
    return '+$coins coins';
  }

  @override
  String courseRewardGot(int coins) {
    return 'Done! +$coins';
  }

  @override
  String arrivedCourseDone(String course, int coins) {
    return 'Mini rally \"$course\" complete! +$coins coins';
  }

  @override
  String get ridingTrainLabel => 'Your train';

  @override
  String departedAgo(int minutes) {
    return 'Left $minutes min ago · On board';
  }

  @override
  String get departedJustNow => 'Just left · On board';

  @override
  String get switchTrainButton => 'Change';

  @override
  String get pickTrainTitle => 'Choose your train';

  @override
  String get pickTrainHint => 'Pick a train that already left, or an express';

  @override
  String get alreadyBoardedSection => 'Already running';

  @override
  String get upcomingTrainsSection => 'Next departures';

  @override
  String get syncStationButton => 'Sync stop';

  @override
  String get syncStationTitle => 'Which stop are you at?';

  @override
  String get syncStationHint => 'Tap your current stop to resync arrival times';

  @override
  String get syncAtStation => 'At stop';

  @override
  String get syncJustLeft => 'Just left';

  @override
  String passingStopsNote(int count) {
    return 'Skips $count';
  }

  @override
  String routeEta(String time) {
    return 'Arrives $time';
  }

  @override
  String get estimateModeChip => 'Estimated from start';

  @override
  String get gpsMatchedTrain => 'Matched by GPS';

  @override
  String trainTimeRange(String dep, String arr) {
    return '$dep → $arr';
  }

  @override
  String get viewStopsButton => 'Stops';

  @override
  String get positionLiveOdpt => 'Live position & delay: ODPT Open Data';

  @override
  String get alreadyOnBoard => 'On board';

  @override
  String get waitingAtPlatformBadge => 'Waiting at platform';

  @override
  String get waitingAutoDetectHint => 'Starts by GPS when the train leaves';

  @override
  String get waitingManualHint => 'Starts when the train moves, or tap below';

  @override
  String get boardNowButton => 'I\'m on board · Go';

  @override
  String get rideTimeLabel => 'Ride time';

  @override
  String get ifDepartNowLabel => 'If boarding now';

  @override
  String get countdownPausedNote =>
      'Arrival countdown stays paused until you board';

  @override
  String get autoStartTimetable => 'Started at the departure time';

  @override
  String get autoStartMotion => 'The train moved, so tracking started';

  @override
  String get autoStartGps => 'GPS saw the train leave';

  @override
  String get boardedManual => 'Started when you boarded';

  @override
  String get notBoardedButton => 'Not on yet';

  @override
  String get waitingTimetableHint =>
      'Starts at departure or when the train moves';

  @override
  String get departTimePassed => 'Departure time passed · checking next';

  @override
  String get arriveWithTrainLabel => 'Arrive on it';

  @override
  String get pickTrainStartTitle => 'Which train are you taking?';

  @override
  String get pickTrainBoardedTitle => 'Which train are you on?';

  @override
  String get pickTrainStartHint =>
      'We follow that train\'s timetable, so tracking is more accurate';

  @override
  String get pickTrainSuggested => 'Best';

  @override
  String get pickedTrainMissed =>
      'You can\'t make that train anymore. Please pick another one.';

  @override
  String get waitingChosenTrainHint =>
      'Starts by itself when your train leaves';

  @override
  String missedChosenTrainNote(String time) {
    return 'You still seem to be at the station, so we switched to the $time train';
  }
}
