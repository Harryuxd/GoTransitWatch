# App Privacy Questionnaire Notes

## Tracking

- Tracking across apps/websites: No
- ATT prompt: No
- Non-personalized ads only: Yes

## Data categories to review in App Store Connect

### Location

- Used for app functionality
- Not required to use core schedule, map, or union features
- Requested only after the user enables location-based station suggestions

### Identifiers / diagnostics / usage

- Review Google AdMob SDK disclosures before submitting
- Match App Store Connect answers to the exact SDK configuration shipped in this build

### Purchases

- Subscription status is used for app functionality
- Billing and subscription processing are handled by Apple

## Permission matrix

- Location: nearby station sorting and optional auto-switching of departure station
- Calendar: add a selected departure to the user's calendar
- Notifications: trip reminder notifications
- Live Activities: active reminder status on the Lock Screen and Dynamic Island
