# 🚀 VOIDCORE VPN 2.4.0

A monetization foundation update introducing VCoin wallets, subscription plans, and daily VPN quota entitlements.

## 💳 Store & Wallet
- Added the 2.4.0 release track for VCoin wallets, subscription products, and manual payment review.
- Subscriptions are designed for both VCoin checkout and manual cash payment with receipt review.
- Added eight subscription catalog variants: Plus and Pro, each available for 1, 3, 6, and 12 months.
- Plus includes a 50 GB daily quota; Pro includes a 150 GB daily quota.
- Free accounts use a 5 GB daily quota.
- Daily quota dates and reset timestamps use the `Asia/Tehran` timezone (00:00 Iran time).
- Plan prices remain disabled until configured by an administrator; no prices are assumed.

## 🛡️ Admin Panel
- Keep administration focused on four sections: Dashboard, Accounts, Store, and Payments & Orders.
- Account management will include VCoin balance adjustments and subscription grants.
- Store management will include VCoin packages, the eight subscription variants, prices, and categories.

## ⚠️ Quota enforcement status
- Added database fields for plan tier, daily quota, device limit, and connection priority.
- Added the daily-usage ledger and a read-only entitlement RPC.
- Usage writes are intentionally not exposed to the mobile client. Trusted traffic collection and enforcement in the primary VOIDCORE tunnel are still required before quotas can be treated as tamper-resistant or enabled for users.
- V2RayNG, DNS Changer, and other independent app features must remain outside the primary VOIDCORE VPN quota.

## 🔧 Stability
- Android app version: **2.4.0** (build **38**).

---

**VOIDCORE VPN**  
*Privacy. Connectivity. Control.*
