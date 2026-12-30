/// A status commit is separate from the provider accepting a code request.
/// Earlier servers omit this field, so do not promise that a code was sent.
bool deliveryCodeUnconfirmed(String status, Map<String, dynamic> response) =>
    status == 'Out for Delivery' &&
    response['success'] == true &&
    response['otp_dispatch_accepted'] != true;

const deliveryCodeWarning =
    'Status saved. Code delivery is unconfirmed. Contact dispatch before handover.';
