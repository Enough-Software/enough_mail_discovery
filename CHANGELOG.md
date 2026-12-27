## 2.0.0

* **Breaking:** Adopt the `enough_mail` configuration API and JSON format. `ServerConfig` is now immutable, its core fields are required and non-nullable, and `ServerConfig.empty()` and `copyWith()` are available.
* Add `Discover.probeHosts()` to probe known incoming and outgoing hosts independently, without a mail account or credentials.
* Bound discovery HTTP requests by time, body size (1 MiB), and redirect count; reject HTTPS downgrades and mark results obtained via the HTTP fallback with `ClientConfig.isFromInsecureSource`.
* `forceSslConnection` updates all preferred server settings. Browsers automatically skip socket probing and reject redirects that cannot be checked, rather than following them automatically.
* The package and its unit tests can run on the Dart SDK without Flutter.

## 1.0.4

* Fix autodiscovery to accept valid XML autoconfig responses starting with `<` while still rejecting HTML pages ([#1](https://github.com/Enough-Software/enough_mail_discovery/pull/1)).
* Close sockets after probing mail servers to avoid leaking connections ([#2](https://github.com/Enough-Software/enough_mail_discovery/pull/2)).
* Upgrade `xml` to 7.0.0 and raise the minimum SDK versions to Dart 3.11.5 and Flutter 3.41.7.
* Add regression tests for autoconfig parsing and socket cleanup, simplify the example app's smoke test, and update analyzer settings.

Thanks to [Saiyam Verma (@Vermasaiyam)](https://github.com/Vermasaiyam) for both autodiscovery fixes!

## 1.0.3
* Chore: update dependencies

## 1.0.2
* Chore: update dependencies

## 1.0.2
* Fork DSN look-up from [basic_utils](https://github.com/Ephenodrom/Dart-Basic-Utils) into enough_mail_discovery to ensure full web-compatibility
* Improve documentation


## 1.0.1
* Improve documentation
* Add build dependency

## 1.0.0

* Initial release
