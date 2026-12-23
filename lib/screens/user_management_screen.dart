import 'package:material_ui/material_ui.dart';

import '../services/firebase_auth_service.dart';
import '../state/erp_store.dart';
import '../widgets/erp_button.dart';

class UserManagementScreen extends StatefulWidget {
  final ErpStore store;

  const UserManagementScreen({super.key, required this.store});

  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen> {
  String _searchQuery = '';
  String _roleFilter = 'all'; // 'all', 'admin', 'cashier', 'disabled'

  ErpStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    final accounts = store.staffAccounts;
    final adminCount = accounts.where((a) => a.isAdmin).length;
    final activeCashierCount = accounts
        .where((a) => !a.isAdmin && a.active)
        .length;
    final disabledCount = accounts.where((a) => !a.active).length;

    final q = _searchQuery.trim().toLowerCase();
    final filtered = accounts.where((a) {
      if (_roleFilter == 'admin' && !a.isAdmin) return false;
      if (_roleFilter == 'cashier' && a.isAdmin) return false;
      if (_roleFilter == 'disabled' && a.active) return false;
      if (q.isEmpty) return true;
      return a.displayName.toLowerCase().contains(q) ||
          a.email.toLowerCase().contains(q);
    }).toList();

    return Container(
      color: const Color(0xFFF7F7F8),
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1400),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Executive Header
              Wrap(
                spacing: 16,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'User & Role Management',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111114),
                          letterSpacing: -0.4,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Manage staff logins and strict role access — cashier accounts are locked to POS billing.',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      ErpButton(
                        label: store.isLoadingStaff
                            ? 'Refreshing...'
                            : 'Refresh',
                        icon: Icons.refresh_rounded,
                        variant: ErpButtonVariant.outline,
                        onPressed: store.isLoadingStaff
                            ? null
                            : () => store.loadStaffAccounts(),
                      ),
                      ErpButton(
                        label: 'Add Cashier Account',
                        icon: Icons.person_add_alt_1_rounded,
                        variant: ErpButtonVariant.primary,
                        onPressed: () => _showAddCashierDialog(context),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Summary KPI Strip
              LayoutBuilder(
                builder: (context, constraints) {
                  final w = constraints.maxWidth;
                  final cols = w >= 980 ? 4 : (w >= 540 ? 2 : 1);
                  const spacing = 14.0;
                  final itemWidth = (w - spacing * (cols - 1)) / cols;
                  final stats = [
                    _UserStat(
                      label: 'Total Staff Accounts',
                      value: '${accounts.length}',
                      icon: Icons.groups_rounded,
                      color: const Color(0xFFC4161C),
                      bg: const Color(0xFFFEF2F2),
                    ),
                    _UserStat(
                      label: 'Administrators',
                      value: '$adminCount',
                      icon: Icons.admin_panel_settings_rounded,
                      color: const Color(0xFF0369A1),
                      bg: const Color(0xFFF0F9FF),
                    ),
                    _UserStat(
                      label: 'Active Cashiers',
                      value: '$activeCashierCount',
                      icon: Icons.point_of_sale_rounded,
                      color: const Color(0xFF059669),
                      bg: const Color(0xFFECFDF5),
                    ),
                    _UserStat(
                      label: 'Disabled Accounts',
                      value: '$disabledCount',
                      icon: Icons.block_rounded,
                      color: disabledCount > 0
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF64748B),
                      bg: disabledCount > 0
                          ? const Color(0xFFFEF2F2)
                          : const Color(0xFFF4F4F5),
                    ),
                  ];

                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: stats
                        .map(
                          (s) => SizedBox(
                            width: itemWidth,
                            child: _buildStatCard(s),
                          ),
                        )
                        .toList(),
                  );
                },
              ),
              const SizedBox(height: 16),

              // Error Banner (if any)
              if (store.staffError != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFCA5A5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: Color(0xFFDC2626),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          store.staffError!,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF991B1B),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Search & Filter Bar
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE4E4E7)),
                ),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 320,
                      child: TextField(
                        decoration: InputDecoration(
                          hintText: 'Search staff by name or email...',
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 20,
                          ),
                          isDense: true,
                          filled: true,
                          fillColor: const Color(0xFFF7F7F8),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(
                              color: Color(0xFFE4E4E7),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(
                              color: Color(0xFFE4E4E7),
                            ),
                          ),
                        ),
                        onChanged: (v) => setState(() => _searchQuery = v),
                      ),
                    ),
                    ErpFilterChip(
                      icon: Icons.people_outline_rounded,
                      label: 'All (${accounts.length})',
                      selected: _roleFilter == 'all',
                      onSelected: (bool _) =>
                          setState(() => _roleFilter = 'all'),
                    ),
                    ErpFilterChip(
                      icon: Icons.admin_panel_settings_outlined,
                      label: 'Admins ($adminCount)',
                      selected: _roleFilter == 'admin',
                      onSelected: (bool _) =>
                          setState(() => _roleFilter = 'admin'),
                    ),
                    ErpFilterChip(
                      icon: Icons.point_of_sale_outlined,
                      label: 'Cashiers (${accounts.length - adminCount})',
                      selected: _roleFilter == 'cashier',
                      onSelected: (bool _) =>
                          setState(() => _roleFilter = 'cashier'),
                    ),
                    ErpFilterChip(
                      icon: Icons.block_outlined,
                      label: 'Disabled ($disabledCount)',
                      selected: _roleFilter == 'disabled',
                      onSelected: (bool _) =>
                          setState(() => _roleFilter = 'disabled'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Staff Directory List
              Expanded(
                child: store.isLoadingStaff && accounts.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : filtered.isEmpty
                    ? _buildEmptyState(context, accounts.isEmpty)
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) =>
                            _buildStaffCard(context, filtered[index]),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatCard(_UserStat s) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE4E4E7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: s.bg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(s.icon, color: s.color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  s.value,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: s.color,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, bool noAccounts) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 440),
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE4E4E7)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.manage_accounts_outlined,
                size: 36,
                color: Color(0xFFC4161C),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              noAccounts ? 'No Staff Accounts Yet' : 'No Matching Accounts',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Color(0xFF111114),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              noAccounts
                  ? 'Create a cashier login to restrict staff to POS billing only.'
                  : 'Try clearing your search or switching the role filter.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
            if (noAccounts) ...[
              const SizedBox(height: 16),
              ErpButton(
                label: 'Add Cashier Account',
                icon: Icons.person_add_alt_1_rounded,
                variant: ErpButtonVariant.primary,
                onPressed: () => _showAddCashierDialog(context),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStaffCard(BuildContext context, AppUserAccount account) {
    final isSelf = account.uid == store.currentLocalUserId;
    final roleColor = account.isAdmin
        ? const Color(0xFFC4161C)
        : const Color(0xFF0D9488);
    final roleBg = account.isAdmin
        ? const Color(0xFFFEF2F2)
        : const Color(0xFFF0FDFA);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: account.active
              ? const Color(0xFFE4E4E7)
              : const Color(0xFFFECACA),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: roleBg,
                child: Icon(
                  account.isAdmin
                      ? Icons.admin_panel_settings_rounded
                      : Icons.point_of_sale_rounded,
                  color: roleColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        account.displayName,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111114),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: roleBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          account.isAdmin ? 'ADMIN' : 'CASHIER',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: roleColor,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: account.active
                              ? const Color(0xFFECFDF5)
                              : const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          account.active ? 'ACTIVE' : 'DISABLED',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: account.active
                                ? const Color(0xFF059669)
                                : const Color(0xFFDC2626),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: account.hasPin
                              ? const Color(0xFFEFF6FF)
                              : const Color(0xFFF4F4F5),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          account.hasPin ? 'PIN SET' : 'NO PIN',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: account.hasPin
                                ? const Color(0xFF1D4ED8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    account.email,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ErpButton(
                label: isSelf ? 'Edit My Login & PIN' : 'Edit / Set PIN',
                icon: Icons.edit_outlined,
                variant: ErpButtonVariant.outline,
                compact: true,
                onPressed: () => _showEditAccountDialog(context, account),
              ),
              if (isSelf)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF4F4F5),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0xFFE4E4E7)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.verified_user_rounded,
                        size: 15,
                        color: Color(0xFFC4161C),
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Current Session',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ErpButton(
                  label: account.active ? 'Disable Account' : 'Enable Account',
                  icon: account.active
                      ? Icons.block_rounded
                      : Icons.check_circle_outline_rounded,
                  variant: account.active
                      ? ErpButtonVariant.outline
                      : ErpButtonVariant.primary,
                  compact: true,
                  onPressed: () async {
                    final err = await store.toggleStaffActive(account);
                    if (err != null && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: const Color(0xFFDC2626),
                          content: Text(err),
                        ),
                      );
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showAddCashierDialog(BuildContext context) async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    bool obscure = true;
    bool obscurePin = true;
    bool saving = false;
    String? dialogError;

    InputDecoration fieldDec(
      String label,
      IconData icon, {
      String? hint,
      Widget? suffixIcon,
    }) {
      return InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: 18, color: const Color(0xFF64748B)),
        suffixIcon: suffixIcon,
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF7F7F8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFE4E4E7)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFE4E4E7)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFC4161C), width: 1.5),
        ),
      );
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.person_add_alt_1_rounded,
                      color: Color(0xFFC4161C),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Create Cashier Account',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF111114),
                          ),
                        ),
                        const Text(
                          'Creates an offline account on this device, locked to Cashier POS.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 440,
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (dialogError != null) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFFCA5A5)),
                          ),
                          child: Text(
                            dialogError!,
                            style: const TextStyle(
                              color: Color(0xFFDC2626),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                      TextFormField(
                        controller: nameCtrl,
                        textInputAction: TextInputAction.next,
                        decoration: fieldDec(
                          'Cashier Name / Counter',
                          Icons.badge_outlined,
                          hint: 'e.g. Cashier Desk 01',
                        ),
                        validator: (v) {
                          if (v == null || v.trim().length < 2) {
                            return 'Enter a cashier name (min 2 characters)';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        decoration: fieldDec(
                          'Email Address',
                          Icons.email_outlined,
                          hint: 'cashier1@yourshop.com',
                        ),
                        validator: (v) {
                          final trimmed = v?.trim() ?? '';
                          if (trimmed.isEmpty ||
                              !trimmed.contains('@') ||
                              !trimmed.contains('.')) {
                            return 'Enter a valid email address';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: passwordCtrl,
                        obscureText: obscure,
                        decoration: fieldDec(
                          'Password (min 6 characters)',
                          Icons.lock_outline,
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () {
                              setDialogState(() => obscure = !obscure);
                            },
                          ),
                        ),
                        validator: (v) {
                          if (v == null || v.length < 6) {
                            return 'Password must be at least 6 characters';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: pinCtrl,
                        obscureText: obscurePin,
                        keyboardType: TextInputType.number,
                        decoration: fieldDec(
                          'Quick Login PIN (4-8 digits, optional)',
                          Icons.pin_outlined,
                          hint: 'e.g. 1234',
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscurePin
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () {
                              setDialogState(() => obscurePin = !obscurePin);
                            },
                          ),
                        ),
                        validator: (v) {
                          final trimmed = (v ?? '').trim();
                          if (trimmed.isNotEmpty &&
                              !RegExp(r'^\d{4,8}$').hasMatch(trimmed)) {
                            return 'Enter 4 to 8 digits for Quick PIN';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                ErpButton(
                  label: 'Cancel',
                  variant: ErpButtonVariant.outline,
                  onPressed: saving
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                ),
                ErpButton(
                  label: saving ? 'Creating...' : 'Create Cashier',
                  icon: Icons.check_rounded,
                  variant: ErpButtonVariant.primary,
                  onPressed: saving
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setDialogState(() {
                            saving = true;
                            dialogError = null;
                          });

                          final err = await store.createCashierAccount(
                            name: nameCtrl.text.trim(),
                            email: emailCtrl.text.trim(),
                            password: passwordCtrl.text,
                            pin: pinCtrl.text.trim().isEmpty
                                ? null
                                : pinCtrl.text.trim(),
                          );

                          if (!dialogContext.mounted) return;
                          if (err != null) {
                            setDialogState(() {
                              saving = false;
                              dialogError = err;
                            });
                            return;
                          }

                          final createdEmail = emailCtrl.text.trim();
                          Navigator.of(dialogContext).pop();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: const Color(0xFF059669),
                                content: Text(
                                  'Cashier account "$createdEmail" created.',
                                ),
                              ),
                            );
                          }
                        },
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showEditAccountDialog(
    BuildContext context,
    AppUserAccount account,
  ) async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: account.displayName);
    final emailCtrl = TextEditingController(text: account.email);
    final passwordCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    bool obscurePassword = true;
    bool obscurePin = true;
    bool clearPin = false;
    bool saving = false;
    String? dialogError;

    InputDecoration fieldDec(
      String label,
      IconData icon, {
      String? hint,
      Widget? suffixIcon,
    }) {
      return InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: 18, color: const Color(0xFF64748B)),
        suffixIcon: suffixIcon,
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF7F7F8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFE4E4E7)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFE4E4E7)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFC4161C), width: 1.5),
        ),
      );
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    account.isAdmin
                        ? 'Edit Administrator Credentials & PIN'
                        : 'Edit Cashier Account & PIN',
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111114),
                    ),
                  ),
                  Text(
                    account.email,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Form(
                    key: formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (dialogError != null) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFFCA5A5),
                              ),
                            ),
                            child: Text(
                              dialogError!,
                              style: const TextStyle(
                                color: Color(0xFFDC2626),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        TextFormField(
                          controller: nameCtrl,
                          textInputAction: TextInputAction.next,
                          decoration: fieldDec(
                            'Display Name / Username',
                            Icons.badge_outlined,
                          ),
                          validator: (v) {
                            if (v == null || v.trim().length < 2) {
                              return 'Enter a display name (min 2 characters)';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          decoration: fieldDec(
                            'Login Email Address',
                            Icons.email_outlined,
                          ),
                          validator: (v) {
                            final trimmed = v?.trim() ?? '';
                            if (trimmed.isEmpty ||
                                !trimmed.contains('@') ||
                                !trimmed.contains('.')) {
                              return 'Enter a valid email address';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: passwordCtrl,
                          obscureText: obscurePassword,
                          textInputAction: TextInputAction.next,
                          decoration: fieldDec(
                            'New Password (leave blank to keep current)',
                            Icons.lock_outline,
                            hint: 'Min 6 characters for strong password',
                            suffixIcon: IconButton(
                              icon: Icon(
                                obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed: () {
                                setDialogState(
                                  () => obscurePassword = !obscurePassword,
                                );
                              },
                            ),
                          ),
                          validator: (v) {
                            if (v != null && v.isNotEmpty && v.length < 6) {
                              return 'New password must be at least 6 characters';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: pinCtrl,
                          enabled: !clearPin,
                          obscureText: obscurePin,
                          keyboardType: TextInputType.number,
                          decoration: fieldDec(
                            account.hasPin
                                ? 'New Quick PIN (leave blank to keep existing)'
                                : 'Set Quick Login PIN (4-8 digits)',
                            Icons.pin_outlined,
                            hint: 'e.g. 2468',
                            suffixIcon: IconButton(
                              icon: Icon(
                                obscurePin
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed: () {
                                setDialogState(() => obscurePin = !obscurePin);
                              },
                            ),
                          ),
                          validator: (v) {
                            if (clearPin) return null;
                            final trimmed = (v ?? '').trim();
                            if (trimmed.isNotEmpty &&
                                !RegExp(r'^\d{4,8}$').hasMatch(trimmed)) {
                              return 'Enter 4 to 8 numeric digits';
                            }
                            return null;
                          },
                        ),
                        if (account.hasPin) ...[
                          const SizedBox(height: 6),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text(
                              'Remove existing Quick PIN',
                              style: TextStyle(fontSize: 12.5),
                            ),
                            value: clearPin,
                            onChanged: saving
                                ? null
                                : (val) => setDialogState(() {
                                    clearPin = val ?? false;
                                    if (clearPin) pinCtrl.clear();
                                  }),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                ErpButton(
                  label: 'Cancel',
                  variant: ErpButtonVariant.outline,
                  onPressed: saving
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                ),
                ErpButton(
                  label: saving ? 'Saving...' : 'Save Changes',
                  icon: Icons.check_rounded,
                  variant: ErpButtonVariant.primary,
                  onPressed: saving
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setDialogState(() {
                            saving = true;
                            dialogError = null;
                          });

                          final err = await store.updateStaffAccount(
                            uid: account.uid,
                            name: nameCtrl.text.trim(),
                            email: emailCtrl.text.trim(),
                            newPassword: passwordCtrl.text.isEmpty
                                ? null
                                : passwordCtrl.text,
                            newPin: clearPin || pinCtrl.text.trim().isEmpty
                                ? null
                                : pinCtrl.text.trim(),
                            clearPin: clearPin,
                          );

                          if (!dialogContext.mounted) return;
                          if (err != null) {
                            setDialogState(() {
                              saving = false;
                              dialogError = err;
                            });
                            return;
                          }

                          Navigator.of(dialogContext).pop();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: const Color(0xFF059669),
                                content: Text(
                                  'Updated account "${emailCtrl.text.trim()}" and queued live sync.',
                                ),
                              ),
                            );
                          }
                        },
                ),
              ],
            );
          },
        );
      },
    );
    nameCtrl.dispose();
    emailCtrl.dispose();
    passwordCtrl.dispose();
    pinCtrl.dispose();
  }
}

class _UserStat {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final Color bg;

  const _UserStat({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.bg,
  });
}
