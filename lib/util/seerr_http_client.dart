import 'package:http/http.dart' as http;

import 'package:fladder/util/http_overrides_helper.dart';

http.Client createSeerrHttpClient() => createFladderHttpClient();
