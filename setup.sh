#!/bin/bash
# Pauselock Setup Script

echo "Setting up Pauselock - Deadlock Stats Tracker"
echo "============================================"

# Check if Dart is installed
if ! command -v dart &> /dev/null; then
    echo "Dart is not installed. Please install Dart SDK first."
    exit 1
fi

# Check if Flutter is installed
if ! command -v flutter &> /dev/null; then
    echo "Flutter is not installed. Please install Flutter SDK first."
    exit 1
fi

echo "Setting up Dart API backend..."
cd pauselock-server
dart pub get
echo "Serverpod dependencies installed."

echo "Setting up Flutter frontend..."
cd ../pauselock-app
flutter pub get
echo "Flutter dependencies installed."

echo ""
echo "Setup complete!"
echo ""
echo "Next steps:"
echo "1. Start API: cd pauselock-server && dart bin/server.dart"
echo "2. Start frontend: cd pauselock-app && flutter run -d chrome"
echo "3. Read DEPLOYMENT.md before configuring an administrator or deploying"
echo ""
echo "Visit http://localhost:8080/health for the API. Flutter prints the web development URL when it starts."
