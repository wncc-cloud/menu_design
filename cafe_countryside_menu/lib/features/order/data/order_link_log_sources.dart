/// Bug Log sources of the customer order link (phase25-pre, P29). All three are
/// on the anonymous allow-list (`kCustomerLogSources` and `boundedLogOk()` in
/// firestore.rules), so one menu rules deploy covers viewing and, later, adding.
const orderLinkPageSource = 'OrderLink.page';

/// Reserved for adding items from the link (Increment D2): not written yet.
const orderLinkAddOnCreateSource = 'OrderLink.addOn.create';

/// Reserved for the add-on status block (Increment D2): not written yet.
const orderLinkAddOnStatusSource = 'OrderLink.addOn.status';
