/// The version people see and the one releases are compared with. A test keeps it equal to pubspec.yaml.
const appVersion = '1.1.0';

/// Tells two builds of one version apart. Empty when the app was not built on GitHub.
const appBuild = String.fromEnvironment('BUILD');
