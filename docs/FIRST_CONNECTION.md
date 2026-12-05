# How a customer and a delivery partner connect (first time)

This is the flow the app now follows (in demo mode), and what the backend will do for real.
Database: `backend/db/migrations/003_connection.sql`. Test: `backend/db/tests/partner_matching.sql`.

## 1. Partner gets ready (before any customer can see them)

| Step | Partner app | Admin web |
|---|---|---|
| Sign up | "I deliver water" › phone OTP | — |
| KYC | PAN/Aadhaar ref, licence, RC, insurance, PUC, **BIS licence**, bank account | Verifies each document |
| Service area | Draws the area on a map (circle or polygon), or picks pincodes; sets capacity (max customers) and delivery slots | **Approves the area** (or edits it) |
| Team | Adds riders by phone number; assigns routes and vehicles | — |
| Go live | Partner status `active`, area `approved` | Can pause a partner or area any time |

A partner is shown to a customer **only if** the partner is active, the area is approved, and the
customer's pin is inside that area.

## 2. Customer finds a partner

1. **Login** with phone OTP.
2. **Address, once:** "Use my current location" asks for location permission *while using the app*,
   drops a pin on the building, then the customer types flat/building, landmark and **floor**.
   Floor decides Standard (ground/1st) or Premium (2nd+).
3. **Find Delivery Partner:** the server runs `partners_for_point(lat, lng)`:
   - only partners whose approved area covers the pin
   - partners at capacity are shown greyed: "Not taking new customers"
   - sorted by nearest, then rating
4. **Nobody covers the pin:** "We're not in your area yet":
   - **Notify me** › row in `area_waitlist` (admin sees demand by pincode and can recruit partners)
   - **Use a different address**
   - **Invite a water supplier** (share link)

## 3. The request and acceptance

```
Customer pays ──► payment AUTHORIZED (on hold, not charged)
              ──► partner_connections.status = requested, respond_by = now + 120 min
Partner (owner) sees "New customer request" on Today:
     name, address, floor, plan, distance from nearest route, amount held, time left
  ├─ Accept & assign ──► picks rider/route ──► payment CAPTURED ──► status accepted
  │                      first delivery = next morning after the 8 PM cut-off
  ├─ Decline (reason) ─► hold RELEASED ──► customer: "Choose another partner"
  └─ No answer by respond_by ─► expired, hold released (same as decline)
Customer can cancel while waiting ─► hold released.
```

- Razorpay supports authorize-then-capture, so the customer is never charged for a partner who says no.
- One open request per address at a time (database unique index).
- Admin settings: `partner_accept_window_min` (120), `partner_auto_accept` (off). With auto-accept on,
  requests inside an approved area and under capacity are accepted instantly.

## 4. First delivery

- Partner Today shows "Starting tomorrow: Aarav Patel · Floor 1 · rider Suresh".
- Rider's list marks the customer **NEW** with landmark, floor and map pin.
- At the door: rider scans the customer's QR, or enters the 4-digit code. If the pin was wrong,
  the rider can suggest a corrected pin, and the customer confirms it.
- Customer gets "Delivered", and the 3-hour issue window starts. Partner pay sits in Processing for those 3 hours.

## 5. How location is used (and not used)

| Who | When | Why | Stored |
|---|---|---|---|
| Customer | Once, when saving an address (can type instead) | Match partners, guide the rider | Address lat/lng |
| Rider | **Only while On Duty** (foreground notification visible) | Live "arriving" for customers, route order, proof of delivery, admin trace | `location_pings`, kept 30 days |
| Delivery proof | At "Mark delivered" | Check the rider is within 150 m of the pin, else flag for admin | `deliveries.proof_lat/lng` |

Settings: `rider_ping_seconds` (30), `delivery_geofence_m` (150), `location_retention_days` (30).
No background tracking of customers. Off duty means no rider tracking.

Google Maps: map display in the Android/iOS SDKs is free. Places autocomplete and geocoding are billed
per request, so the app uses the GPS pin first and calls geocoding once per saved address.

## 6. Demo in the app today (no server yet)

1. **Customer:** log in with a new number › Use demo code › address
   (try "Demo: try a pin outside the service area" to see the waitlist) ›
   Find Delivery Partner › Ramesh › plan › Pay.
   You see "Request sent… ₹587 on hold".
2. **Partner:** Account › Logout › "I deliver water" › any number › Use demo code.
   Today shows **New customer request** › Accept & assign › pick a rider.
3. **Customer again:** log out › log in with the **same number** › Home shows
   "Ramesh Patel accepted! First delivery …".
   Or choose Decline in step 2 and see "can't take you right now… hold released".
