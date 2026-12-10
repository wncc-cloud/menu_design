/// phase25-pre C — every text of the customer's order link, in Hindi and
/// English. Owner, 2026-12-05 (replaces "both everywhere" of 2026-12-04): only
/// the texts marked `both` (the customer waits, or must act, on added items)
/// show Hindi with the English under it; all others show English. The Hindi is
/// a draft for a Hindi speaker to check (Q10).
library;

class LinkText {
  final String hi;
  final String en;

  /// Shown in Hindi and English; otherwise only [en] is shown.
  final bool both;
  const LinkText(this.hi, this.en, {this.both = false});
}

const kLinkTitle = LinkText('आपका ऑर्डर', 'Your order');
const kLinkLoading = LinkText('ऑर्डर खोल रहे हैं…', 'Opening your order…');
const kLinkOrderNumber = LinkText('ऑर्डर नंबर', 'Order number');
const kLinkTakeaway = LinkText('पार्सल', 'Takeaway');
const kLinkDelivered = LinkText('दिया गया', 'Delivered');
const kLinkNotDelivered = LinkText('अभी नहीं दिया गया', 'Not delivered yet');
const kLinkCancelled = LinkText('रद्द', 'Cancelled');
const kLinkDiscount = LinkText('छूट', 'Discount');
const kLinkTotal = LinkText('कुल', 'Total');
const kLinkOrderComplete = LinkText('ऑर्डर पूरा हुआ', 'Order complete');
const kLinkRefresh = LinkText('रीफ़्रेश करें', 'Refresh');
const kLinkTryAgain = LinkText('फिर कोशिश करें', 'Try again');
const kLinkAnyone = LinkText('जिसके पास यह लिंक है, वह यह ऑर्डर देख सकता है।', 'Anyone with this link can see this order.');
const kLinkEndedText = LinkText(
    'यह लिंक बंद हो चुका है। मदद चाहिए तो काउंटर पर पूछें।', 'This link has ended. Ask at the counter if you need help.');
const kLinkOfflineText = LinkText('इंटरनेट नहीं मिल रहा। कनेक्शन जाँचें और फिर कोशिश करें।',
    'No internet connection. Check your connection and try again.');
const kLinkErrorText = LinkText('अभी ऑर्डर नहीं दिखा पा रहे। फिर कोशिश करें या काउंटर पर पूछें।',
    "We can't show your order right now. Try again, or ask at the counter.");
const kLinkMyOrder = LinkText('मेरा ऑर्डर', 'My order');
const kLinkSeeMyOrder = LinkText('मेरा ऑर्डर देखें', 'See my order');

LinkText linkTable(String table) => LinkText('टेबल $table', 'Table $table');
LinkText linkBalance(String amount) => LinkText('काउंटर पर $amount देने हैं', '$amount to pay at the counter');
LinkText linkUnpaid(String amount) =>
    LinkText('अभी भुगतान नहीं हुआ: काउंटर पर $amount दें', 'Not paid yet: $amount to pay at the counter');
LinkText linkUpdated(String time) => LinkText('आख़िरी अपडेट $time', 'Last updated $time');
LinkText linkEndsAt(String time) => LinkText('यह लिंक $time पर बंद होगा', 'Ends at $time');
LinkText linkRefreshFailed(String time) =>
    LinkText('रीफ़्रेश नहीं हो सका। नीचे $time की जानकारी है।', 'Could not refresh. This is what we had at $time.');

// ── Adding items from the link (phase25-pre D2) ─────────────────────────────
const kLinkAddItems = LinkText('और आइटम जोड़ें', 'Add items');
const kLinkCafeClosed = LinkText('कैफ़े अभी बंद है', 'The café is closed');
const kAddTitle = LinkText('आइटम जोड़ें', 'Add items');
const kAddPrices = LinkText('दाम कैफ़े तय करता है।', 'Prices are confirmed by the café.');
const kAddSearch = LinkText('आइटम खोजें', 'Search items');
const kAddUnavailable = LinkText('अभी उपलब्ध नहीं', 'Not available now');
const kAddSend = LinkText('काउंटर पर भेजें', 'Send to the counter');
const kAddSending = LinkText('भेज रहे हैं…', 'Sending…');
const kAddConfirmTitle = LinkText('यह भेजें?', 'Send these items?');
const kAddCafeConfirms = LinkText('पहले कैशियर देखेंगे। उनके हाँ कहने पर ही आपका ऑर्डर पक्का होगा।',
    'The cashier checks it first. Your order is confirmed only after the cashier says yes.', both: true);
const kLinkAddPrompt = LinkText('और कुछ चाहिए? यहीं से ऑर्डर करें', 'Want something more? Order it from here');
const kAddBack = LinkText('वापस', 'Back');
const kAddSendNow = LinkText('भेजें', 'Send');
const kAddChangedTitle = LinkText('आपके आइटम बदल गए हैं', 'Your items have changed');
const kAddChangedKeep = LinkText('नए दाम के साथ भेजें', 'Send with these changes');
const kAddNotAvailable = LinkText('अभी आइटम जोड़ना उपलब्ध नहीं है। काउंटर पर पूछें।',
    'Adding items is not available right now. Please ask at the counter.');
const kAddCapReached = LinkText('इस लिंक से और रिक्वेस्ट नहीं भेजी जा सकती। काउंटर पर ऑर्डर करें।',
    "This link can't take more requests. Please order at the counter.");
const kAddOffline = LinkText('भेजना पक्का नहीं हुआ। इंटरनेट जाँचें और फिर भेजें: यह दो बार नहीं जाएगा।',
    'We could not confirm it was sent. Check your internet and press Send again: it will not be sent twice.', both: true);
const kAddFailed = LinkText('अभी भेज नहीं पाए। फिर कोशिश करें या काउंटर पर पूछें।',
    "We couldn't send this right now. Try again, or ask at the counter.");
const kAddEarlierLanded = LinkText('आपकी पिछली रिक्वेस्ट कैफ़े तक पहुँच गई थी। पहले उसे देखें, फिर ज़रूरत हो तो भेजें।',
    'Your earlier request did reach the café. Check it first, then press Send again if you still need this.');
const kAddArrived = LinkText('आपकी रिक्वेस्ट कैफ़े तक पहुँच गई थी। इसे दोबारा भेजने की ज़रूरत नहीं।',
    'Your request did reach the café. There is no need to send it again.');
const kAddNothingLeft = LinkText('चुने हुए आइटम अब उपलब्ध नहीं हैं।', 'The items you chose are no longer available.');
const kAddMenuFailed = LinkText('मेन्यू नहीं खुल सका। फिर कोशिश करें।', "We couldn't open the menu. Try again.");

LinkText addIntro(int orderNumber) => LinkText(
    'ऑर्डर #$orderNumber में जुड़ेगा, भुगतान काउंटर पर', 'Added to order #$orderNumber, paid at the counter');
LinkText addLineCap(int max) =>
    LinkText('एक बार में ज़्यादा से ज़्यादा $max अलग आइटम', 'Up to $max different items in one request');
LinkText addCount(int count, String amount) =>
    LinkText('$count आइटम · $amount', '$count ${count == 1 ? 'item' : 'items'} · $amount');
LinkText addPriceNow(String name, String from, String to) => LinkText('$name: $from → $to', '$name is now $to (was $from)');
LinkText addGone(String name) => LinkText('$name अब उपलब्ध नहीं', '$name is no longer available');

const kAddStatusUnsent = LinkText('पक्का नहीं कि रिक्वेस्ट पहुँची। नहीं दिखे तो "आइटम जोड़ें" से फिर भेजें।',
    'Not sure your request arrived. If this stays, open Add items and press Send again.', both: true);
const kAddStatusWaiting = LinkText('कैशियर का इंतज़ार', 'Waiting for the cashier', both: true);
const kAddStatusClaimed = LinkText('कैशियर आपकी रिक्वेस्ट देख रहे हैं', 'The cashier has your request', both: true);
const kAddStatusClaimedLong =
    LinkText('अभी तक नहीं जुड़ा। काउंटर पर पूछें।', 'Still not added. Please ask at the counter.', both: true);
const kAddStatusNotAdded = LinkText('कैफ़े ये आइटम नहीं जोड़ सका', 'The café could not add these items', both: true);
const kAddStatusExpired = LinkText('कैफ़े तक यह समय पर नहीं पहुँच सका। काउंटर पर पूछें या फिर भेजें।',
    'The café did not get to this. Please ask at the counter, or send it again.', both: true);
const kAddStatusSeeIt = LinkText('ऑर्डर में देखें (रीफ़्रेश)', 'Refresh to see it');

// The cashier may add only some of what was asked, so neither says "all of it".
LinkText addStatusAdded(int order) => LinkText(
    'ऑर्डर #$order में जुड़ गया। आइटम देखने के लिए रीफ़्रेश करें।', 'Added to order #$order. Refresh to check the items.');
LinkText addStatusNewOrder(int order) => LinkText('कैफ़े ने इसे नया ऑर्डर #$order बनाया। आइटम काउंटर पर जाँच लें।',
    'The café placed these as new order #$order. Check the items at the counter.');
LinkText addStatusAsked(String items) => LinkText('आपने माँगा था: $items', 'You asked for: $items');
LinkText addStatusCode(String code) => LinkText('कोड $code', 'Code $code');
