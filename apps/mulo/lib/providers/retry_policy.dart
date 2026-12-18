/// The Riverpod container's retry policy.
///
/// Riverpod 3 retries every failed provider on its own — unlimited attempts,
/// from 200 ms up to 6.4 s — and **between one attempt and the next the state
/// goes back to `loading`**. A screen that handles the error never sees it: it
/// shows a spinner forever, and whoever uses it has neither a way to understand
/// what happened nor a button to press.
///
/// Here retrying is off for the whole container, in one place, and not
/// provider by provider: the network policy is a decision of the application,
/// not of each single list.
///
/// Whoever wants an automatic backoff writes it here and sees it applied
/// everywhere. It goes to **every** `ProviderScope` and `ProviderContainer`,
/// the tests' included: it belongs to the container, not to the providers, and
/// a container that does not receive it silently retries again.
library;

/// No automatic retry: whoever shows the error offers the action.
Duration? noAutomaticRetry(int retryCount, Object error) => null;
