/// phase25-pre C — every text of the customer's order link, in Hindi and
/// English. Both are shown together (owner, 2026-12-04): Hindi first, English
/// under it. The Hindi is a draft for a Hindi speaker to check (Q10).
library;

class LinkText {
  final String hi;
  final String en;
  const LinkText(this.hi, this.en);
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
