# 🚀 VOIDCORE VPN 2.4.0

A monetization release track for subscriptions, VCoin wallets, manual payments, and account entitlements.

## 💳 Store & Wallet
- Added a Store workspace with subscription catalog, VCoin wallet balance, transaction history, order history, and account notifications.
- Added eight standard Plus and Pro subscription variants: 1, 3, 6, and 12 months.
- Added eight Plus Unlimited and Pro Unlimited variants across the same four durations.
- Admins can mark a plan as Unlimited or configure a finite daily quota; Unlimited plans have no daily data cap.
- Free: 2 GB/day; Plus: 50 GB/day; Pro: 150 GB/day.
- Daily quota windows use the `Asia/Tehran` calendar day and reset at 00:00 Iran time.
- Subscription purchases can use VCoins or manual cash with a private receipt upload and administrator review.
- VCoin packages support base credits and bonus credits; approved manual payments credit the wallet through a server-side transaction.
- Prices and payment methods are managed by administrators; new plans remain disabled until configured.

## 🛡️ Admin Panel
- Restructured the panel into four sections: Dashboard, Accounts, Store, and Payments & Orders.
- Accounts show wallet balances and active subscriptions, with audited VCoin adjustments and manual subscription grants.
- Store administration supports subscription pricing and activation, VCoin package management, payment cards, and product categories.
- Payments & Orders supports private receipt review and atomic approve/reject actions.
- Added separate `manage_store` and `manage_payments` permissions.

## 🗄️ Supabase migrations
Apply these migrations in order before using the Store:
1. `202612290001_voidcore_monetization.sql`
2. `202612290002_subscription_tiers_and_daily_quota.sql`
3. `202612290003_monetization_checkout_and_admin.sql`
4. `202612290003_unlimited_subscription_plans.sql`
5. `202612290004_store_categories_and_admin_policies.sql`

These migrations have been committed to the feature branch but have **not** been applied to the live Supabase project.

## ⚠️ Quota enforcement status
- Added plan entitlement fields, a daily-usage ledger, and the `get_vpn_access()` read-only RPC.
- The mobile client does not write usage counters and does not pretend that its local traffic meter is authoritative.
- Trusted traffic collection and enforcement in the primary VOIDCORE tunnel are still required before quotas can be treated as tamper-resistant or enforced. Until that is implemented, the displayed daily limits are entitlement settings, not a hard network cutoff.
- V2RayNG, DNS Changer, and other independent app features remain outside the primary VOIDCORE quota.

## 🔧 Stability
- Android app version: **2.4.0** (build **38**).
- Android CI runs Flutter analysis and a release APK build on this feature branch.

---

**VOIDCORE VPN**  
*Privacy. Connectivity. Control.*
