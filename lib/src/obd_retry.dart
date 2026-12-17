/// Called before each try of a retrying call, with the try number starting at 1.
typedef OnAttempt = void Function(int attempt);

/// Default number of tries for [Obd2Client.checkVehicle], [Obd2Client.readVin]
/// and [Obd2Client.connect].
const int defaultAttempts = 5;

/// Default pause unit between tries. See [retryPause].
const Duration defaultRetryDelay = Duration(seconds: 1);

/// The pause after the [failedTry]-th failed try: [retryDelay] times
/// [failedTry], so the pauses grow (1x, 2x, 3x, ...).
Duration retryPause(Duration retryDelay, int failedTry) =>
    retryDelay * failedTry;
