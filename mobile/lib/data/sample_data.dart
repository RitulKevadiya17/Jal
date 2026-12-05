import 'models.dart';

/// Sample data that matches the Figma screens. Replaced by API data in Phase 6.
class Sample {
  static const partners = [
    Partner(id: 'p1', name: 'Ramesh Patel', initials: 'RP', rating: 4.8, ratingCount: 312, km: 1.2, area: 'Waghawadi Rd', slots: '7–11 AM, 4–6 PM', since: '2024', tag: 'Most chosen nearby'),
    Partner(id: 'p2', name: 'Shree Aqua Services', initials: 'SA', rating: 4.6, ratingCount: 198, km: 2.0, area: 'Kalanala', slots: '6–10 AM', since: '2023'),
    Partner(id: 'p3', name: 'Kiran Mehta', initials: 'KM', rating: 4.5, ratingCount: 87, km: 2.4, area: 'Ghogha Circle', slots: '8 AM–1 PM', since: '2026', tag: 'New on JalLink'),
    Partner(id: 'p4', name: 'Nilkanth Jal', initials: 'NJ', rating: 4.3, ratingCount: 140, km: 3.1, area: 'Vidyanagar', slots: '7–9 AM, 5–7 PM', since: '2025', acceptingNew: false),
  ];

  static const plans = {
    Tier.standard: [
      PlanOption(id: 's11', jars: 11, validityDays: 45, price: 33000),
      PlanOption(id: 's18', jars: 18, validityDays: 45, price: 51100),
      PlanOption(id: 's27', jars: 27, validityDays: 45, price: 74900),
    ],
    Tier.premium: [
      PlanOption(id: 'p11', jars: 11, validityDays: 45, price: 38500),
      PlanOption(id: 'p18', jars: 18, validityDays: 45, price: 59400),
      PlanOption(id: 'p27', jars: 27, validityDays: 45, price: 86900),
    ],
  };

  static const homeAddress = Address(label: 'Home', line1: 'Flat 4, Shree Complex', area: 'Waghawadi Road, Bhavnagar 364002', floor: 1, note: 'Please ring twice, lift not working.');

  static const inviters = [
    Inviter(name: 'Neha Shah', initials: 'NS', code: 'JAL-NEHA21', linkedOn: '25 Nov'),
  ];

  static const giveSlots = [
    SlotUse(name: 'Rakesh Patel', initials: 'RP', detail: '12 Aug 2026', status: 'used', earned: 3700),
    SlotUse(name: 'Sneha Patel', initials: 'SP', detail: '25 Aug 2026', status: 'used', earned: 4300),
    SlotUse(name: 'Open slot', initials: '+', detail: 'Available to Give', status: 'open', earned: 0),
  ];

  static const credits = [
    CreditEntry(title: 'Used on 27-jar plan', detail: '10 Nov · Standard plan', amount: -25500),
    CreditEntry(title: 'Pooja Desai · Level 3', detail: '10 Oct · 5% of ₹749', amount: 3700),
    CreditEntry(title: 'Sneha Patel · Level 2', detail: '25 Aug · 5% of ₹869', amount: 4300),
    CreditEntry(title: 'Rakesh Patel · Level 1', detail: '12 Aug · 5% of ₹749', amount: 3700),
    CreditEntry(title: 'Earlier referral credit', detail: 'Jan – Jul 2026', amount: 26300),
  ];

  /// Levels received from others (reference: "Levels Received 7 / 10").
  static const levelsReceived = [
    ('Amit Sharma', 'Level 1', '10 Jul 2026', 2500),
    ('Pooja Patel', 'Level 2', '25 Jul 2026', 3000),
    ('Rajesh Mehta', 'Level 1', '02 Aug 2026', 3500),
    ('Neha Desai', 'Level 2', '10 Aug 2026', 2500),
    ('Kiran Joshi', 'Level 3', '18 Aug 2026', 3000),
    ('Hetal Shah', 'Level 1', '05 Sep 2026', 2500),
    ('Vikram Rao', 'Level 2', '01 Oct 2026', 3500),
  ];

  /// People shown on "Select Recipient".
  static const contacts = [
    ('Amit Sharma', '+91 98765 43210', 0xFFF0506E),
    ('Pooja Desai', '+91 98250 11223', 0xFF2F6BF0),
    ('Rajesh Mehta', '+91 98790 55667', 0xFF8B5CF6),
    ('Neha Shah', '+91 99043 77889', 0xFFF5A524),
    ('Prakash Kumar', '+91 98251 33445', 0xFFD946EF),
  ];

  /// Business categories (name, icon key, colour). Admin can add more later.
  static const categories = [
    ('Electrician', 'bolt', 0xFFF97316), ('Embroidery', 'needle', 0xFFE11D48), ('Diamond', 'diamond', 0xFF0EA5E9),
    ('Embroidery Tools', 'machine', 0xFF8B5CF6), ('Fashion & Clothing', 'shirt', 0xFF7C3AED), ('Mobile & Accessories', 'mobile', 0xFF2563EB),
    ('Interior & Furniture', 'sofa', 0xFFF97316), ('Hardware & Tools', 'wrench', 0xFF16A34A), ('Automobile Service', 'car', 0xFFDC2626),
    ('Beauty & Salon', 'scissors', 0xFFDB2777), ('Education & Classes', 'cap', 0xFF2563EB), ('Events & Decoration', 'balloon', 0xFF9333EA),
    ('Real Estate', 'home', 0xFF7C3AED), ('Travel & Tours', 'plane', 0xFF0EA5E9), ('Grocery & Daily Needs', 'basket', 0xFF16A34A),
    ('Other Business', 'dots', 0xFF4F46E5),
  ];

  static const businesses = [
    Business(id: 'b1', name: 'Patel Electricals', category: 'Electrician', rating: 4.8, ratingCount: 32, km: 1.2),
    Business(id: 'b2', name: 'Shree Electric Service', category: 'Electrician', rating: 4.5, ratingCount: 18, km: 2.1),
    Business(id: 'b3', name: 'Apex Electrical Works', category: 'Electrician', rating: 4.7, ratingCount: 27, km: 3.5),
    Business(id: 'b4', name: 'Jalaram Electrical', category: 'Electrician', rating: 4.3, ratingCount: 15, km: 4.0),
    Business(id: 'b5', name: 'Nirmal Electrician', category: 'Electrician', rating: 4.6, ratingCount: 22, km: 4.8),
    Business(id: 'b6', name: 'Patel Kirana Store', category: 'Grocery & Daily Needs', rating: 4.6, ratingCount: 11, km: 0.4),
    Business(id: 'b7', name: 'Shree Embroidery Works', category: 'Embroidery', rating: 4.4, ratingCount: 9, km: 2.6),
  ];

  // ---------------- partner ----------------
  static const stops = [
    Stop(no: 1, customer: 'Aarav Patel', initials: 'AP', address: 'Flat 4, Shree Complex, Waghawadi Rd · 1st floor', tier: Tier.standard, cans: 1, status: StopStatus.pending, note: 'Please ring twice, lift not working.'),
    Stop(no: 2, customer: 'Priya Mehta', initials: 'PM', address: 'A-201, Sunrise Residency · 2nd floor', tier: Tier.premium, cans: 2, status: StopStatus.pending, jarsLeft: 8, planJars: 18),
    Stop(no: 3, customer: 'Kiran Mehta', initials: 'KM', address: 'C-301, Lake View Society · 3rd floor', tier: Tier.premium, cans: 4, status: StopStatus.processing, time: '10:05'),
    Stop(no: 4, customer: 'Vikram Desai', initials: 'VD', address: 'D-402, Shree Heights · Ground', tier: Tier.standard, cans: 3, status: StopStatus.issue, time: '09:12'),
    Stop(no: 5, customer: 'Neha Shah', initials: 'NS', address: 'E-101, Maple Residency · 1st floor', tier: Tier.standard, cans: 1, status: StopStatus.skipped),
    Stop(no: 6, customer: 'Hetal Joshi', initials: 'HJ', address: 'B-7, Kalanala · Ground', tier: Tier.standard, cans: 2, status: StopStatus.done, time: '09:12'),
  ];

  static const riders = [
    Rider(name: 'Ramesh Patel', initials: 'RP', route: 'Route 12', vehicle: 'GJ-04 HJ 2210', assigned: 86, delivered: 54, isYou: true),
    Rider(name: 'Suresh Patil', initials: 'SP', route: 'Route 7', vehicle: 'GJ-04 MN 8871', assigned: 78, delivered: 61),
    Rider(name: 'Mohan A.', initials: 'MA', route: 'Route 3', vehicle: 'GJ-04 QW 1140', assigned: 92, delivered: 48),
  ];

  static const ledger = [
    LedgerEntry(title: 'Earnings · Mon, 30 Nov', detail: '241 cans', amount: 542000, kind: 'earning'),
    LedgerEntry(title: 'Withdrawn to HDFC ••5678', detail: '30 Nov · transferred', amount: -300000, kind: 'withdrawal'),
    LedgerEntry(title: 'Deduction · ticket #JL-2041', detail: 'Leaking jar refunded to customer', amount: -2200, kind: 'deduction'),
    LedgerEntry(title: 'Referral bonus · Amit Patel', detail: '28 Oct · 15 days completed', amount: 100000, kind: 'bonus'),
    LedgerEntry(title: 'Earnings · Sun, 29 Nov', detail: '221 cans', amount: 498000, kind: 'earning'),
  ];

  /// Already credited to the wallet earlier today (sample). Processing comes from state.
  static const todayCredited = 410000;
  static const todayDeliveries = 32;
  static const allCustomers = 120;

  static const teamMembers = [
    ('Amit Parmar', 'DP00234', 'Online'),
    ('Rohan Solanki', 'DP00235', 'Online'),
    ('Vishal Makwana', 'DP00236', 'Busy'),
    ('Mahesh Gohel', 'DP00237', 'Offline'),
    ('Rahul Patel', 'DP00238', 'Online'),
  ];

  static const last7Days = [
    ('Tue, 1 Dec', 542000), ('Mon, 30 Nov', 498000), ('Sun, 29 Nov', 521000), ('Sat, 28 Nov', 465000),
    ('Fri, 27 Nov', 532000), ('Thu, 26 Nov', 490000), ('Wed, 25 Nov', 511000),
  ];

  static const withdrawals = [
    (400000, '1 Dec 2026, 12:30 PM', 'Processing'),
    (200000, '28 Nov 2026, 10:30 AM', 'Transferred'),
    (300000, '25 Nov 2026, 04:20 PM', 'Transferred'),
    (100000, '20 Nov 2026, 11:15 AM', 'Failed'),
  ];

  static const partnerReferrals = [
    ('Amit Patel', 'Joined: 10 Oct 2026', 15, 'Bonus Received', 'Credited on 28 Oct 2026'),
    ('Rakesh Kumar', 'Joined: 05 Oct 2026', 15, 'Bonus Received', 'Credited on 25 Oct 2026'),
    ('Suresh Yadav', 'Joined: 18 Nov 2026', 9, 'In Progress', '6 days remaining'),
    ('Manish Singh', 'Joined: 20 Nov 2026', 7, 'In Progress', '8 days remaining'),
    ('Karan Shah', 'Joined: 12 Sep 2026', 8, 'Not Eligible', 'Inactive'),
  ];
}
