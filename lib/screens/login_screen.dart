import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/erp_models.dart';
import '../services/invoice_settings_service.dart';
import '../state/erp_store.dart';
import '../theme/brand_theme.dart';
import '../widgets/pin_number_pad.dart';

class LoginScreen extends StatefulWidget {
  final ErpStore store;

  const LoginScreen({super.key, required this.store});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _pinFocusNode = FocusNode();

  late final AnimationController _animCtrl;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;

  UserRole _selectedRole = UserRole.admin;
  bool _obscurePassword = true;
  bool _obscurePin = true;
  bool _usePinLogin = false;
  bool _wasNeedsSetup = true;
  bool _isSubmitting = false;
  bool _isCloudConnecting = false;
  String? _authError;

  @override
  void initState() {
    super.initState();
    _wasNeedsSetup = widget.store.needsLocalSetup;
    _usePinLogin = !widget.store.needsLocalSetup;
    widget.store.addListener(_handleStoreUpdate);
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    _fadeAnim = CurvedAnimation(parent: _animCtrl, curve: Curves.easeOutCubic);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.03),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _animCtrl, curve: Curves.easeOutCubic));
    _animCtrl.forward();
  }

  void _handleStoreUpdate() {
    if (!mounted) return;
    final nowNeedsSetup = widget.store.needsLocalSetup;
    if (_wasNeedsSetup &&
        !nowNeedsSetup &&
        _usernameCtrl.text.isEmpty &&
        _passwordCtrl.text.isEmpty) {
      _usePinLogin = true;
    }
    _wasNeedsSetup = nowNeedsSetup;
    setState(() {});
  }

  @override
  void dispose() {
    widget.store.removeListener(_handleStoreUpdate);
    _animCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _pinCtrl.dispose();
    _pinFocusNode.dispose();
    super.dispose();
  }

  bool get _canUsePinLogin =>
      !widget.store.needsLocalSetup || widget.store.allowsDemoLogin;

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;

    if (_canUsePinLogin && _usePinLogin) {
      setState(() {
        _isSubmitting = true;
        _authError = null;
      });
      final error = await widget.store.loginWithPin(
        pin: _pinCtrl.text.trim(),
        expectedRole: _selectedRole,
      );
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _authError = error;
      });
      return;
    }

    if (widget.store.allowsDemoLogin &&
        _usernameCtrl.text.trim().toLowerCase() == 'maincashier@gmail.com') {
      if (_passwordCtrl.text != 'cashier123') {
        setState(() => _authError = 'Invalid cashier password.');
        return;
      }
      widget.store.loginToLowStockCashier();
      return;
    }

    // Local demonstration account; it never authenticates with Firebase.
    if (widget.store.allowsDemoLogin &&
        _usernameCtrl.text.trim().toLowerCase() == 'mainadmin@gmail.com' &&
        _passwordCtrl.text == 'admin123') {
      widget.store.loginToTaxDemo();
      return;
    }

    setState(() {
      _isSubmitting = true;
      _authError = null;
    });

    final error = await widget.store.loginLocally(
      role: widget.store.needsLocalSetup ? UserRole.admin : _selectedRole,
      email: _usernameCtrl.text.trim(),
      password: _passwordCtrl.text,
      setup: widget.store.needsLocalSetup,
    );
    if (!mounted) return;
    setState(() {
      _isSubmitting = false;
      _authError = error;
    });
  }

  Future<void> _connectExistingShop() async {
    final shopCtrl = TextEditingController(
      text: StationPrinterConfig.shopSyncId,
    );
    final chosenShopId = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect to Existing Shop'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter your Shop Sync ID (same ID used on your Cashier/Owner PC) to download staff logins and live shop data.',
                style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: shopCtrl,
                decoration: const InputDecoration(
                  labelText: 'Shop Sync ID',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, shopCtrl.text.trim()),
            child: const Text('Sync Now'),
          ),
        ],
      ),
    );
    shopCtrl.dispose();
    if (chosenShopId == null || !mounted) return;

    setState(() {
      _isCloudConnecting = true;
      _authError = null;
    });
    try {
      await StationPrinterConfig.save(
        printerTerminal: StationPrinterConfig.isPrinterTerminal,
        printerName: StationPrinterConfig.defaultPrinterName,
        silentAutoPrint: StationPrinterConfig.autoSilentPrint,
        autoSendCheckout: StationPrinterConfig.autoSendCheckoutToCashier,
        syncId: chosenShopId,
      );
      await widget.store.syncShopLiveOnce();
      if (!mounted) return;
      if (widget.store.needsLocalSetup) {
        setState(() {
          _authError = widget.store.lastLiveSyncError ??
              'No existing shop accounts found for "${StationPrinterConfig.shopSyncId}" yet.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isCloudConnecting = false);
      }
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    if (widget.store.needsLocalSetup) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Shop Setup Required'),
          content: const Text(
            'No accounts exist on this PC yet. Either create your Super Admin above or tap "Already have a shop? Sync from Cloud" first.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }

    final emailCtrl = TextEditingController(text: _usernameCtrl.text.trim());
    final keyOrPinCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    bool useRecoveryKey = true;
    bool busy = false;
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> submit() async {
            if (busy) return;
            final email = emailCtrl.text.trim();
            final secret = keyOrPinCtrl.text.trim();
            final newPass = newPassCtrl.text;
            if (email.isEmpty || secret.isEmpty || newPass.length < 6) {
              setDialogState(() {
                errorText =
                    'Enter email, ${useRecoveryKey ? 'Recovery Key' : 'Super Admin PIN'}, and a new password (min 6 chars).';
              });
              return;
            }
            setDialogState(() {
              busy = true;
              errorText = null;
            });
            final err = useRecoveryKey
                ? await widget.store.resetPasswordWithRecoveryKey(
                    email: email,
                    recoveryKey: secret,
                    newPassword: newPass,
                  )
                : await widget.store.resetPasswordWithAdminPin(
                    adminPin: secret,
                    targetEmail: email,
                    newPassword: newPass,
                  );
            if (!ctx.mounted) return;
            if (err != null) {
              setDialogState(() {
                busy = false;
                errorText = err;
              });
              return;
            }
            Navigator.pop(ctx);
            if (mounted) {
              setState(() {
                _usernameCtrl.text = email;
                _passwordCtrl.clear();
                _usePinLogin = false;
                _authError = null;
              });
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Password reset successfully! Sign in with your new password.',
                  ),
                ),
              );
            }
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.lock_reset_rounded, color: BrandColors.primary),
                SizedBox(width: 8),
                Expanded(child: Text('Reset Forgotten Password')),
              ],
            ),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: const Text('Recovery Key'),
                            selected: useRecoveryKey,
                            onSelected: busy
                                ? null
                                : (_) => setDialogState(() {
                                    useRecoveryKey = true;
                                    errorText = null;
                                  }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: const Text('Super Admin PIN'),
                            selected: !useRecoveryKey,
                            onSelected: busy
                                ? null
                                : (_) => setDialogState(() {
                                    useRecoveryKey = false;
                                    errorText = null;
                                  }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      useRecoveryKey
                          ? 'Enter your Super Admin email and the 16-character Recovery Key saved from Settings.'
                          : 'Enter the Super Admin 4–8 digit PIN to reset the password for Admin or any Cashier account.',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Account Email',
                        hintText: 'admin@gmail.com',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: keyOrPinCtrl,
                      obscureText: !useRecoveryKey,
                      keyboardType: useRecoveryKey
                          ? TextInputType.text
                          : TextInputType.number,
                      decoration: InputDecoration(
                        labelText: useRecoveryKey
                            ? 'Master Recovery Key (XXXX-XXXX-XXXX-XXXX)'
                            : 'Super Admin PIN (4-8 digits)',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: newPassCtrl,
                      obscureText: true,
                      onSubmitted: (_) => submit(),
                      decoration: const InputDecoration(
                        labelText: 'New Password (min 6 characters)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errorText!,
                        style: const TextStyle(
                          color: Colors.red,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: busy ? null : submit,
                child: Text(busy ? 'Resetting...' : 'Reset Password'),
              ),
            ],
          );
        },
      ),
    );
    emailCtrl.dispose();
    keyOrPinCtrl.dispose();
    newPassCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 900;

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Deep architectural obsidian-crimson backdrop
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF09090B),
                  Color(0xFF141013),
                  Color(0xFF1F0C0E),
                ],
              ),
            ),
          ),
          // Subtle ambient glow orbs
          Positioned(
            top: -160,
            left: -120,
            child: _buildAmbientGlow(
              size: 520,
              color: BrandColors.primary.withValues(alpha: 0.22),
            ),
          ),
          Positioned(
            bottom: -180,
            right: -100,
            child: _buildAmbientGlow(
              size: 560,
              color: BrandColors.primaryDark.withValues(alpha: 0.16),
            ),
          ),
          // Crisp architectural grid texture
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _GridPatternPainter(cellSize: 44, opacity: 0.035),
              ),
            ),
          ),
          // Main centered login card
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(isWide ? 32 : 16),
                child: FadeTransition(
                  opacity: _fadeAnim,
                  child: SlideTransition(
                    position: _slideAnim,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isWide ? 1040 : 480,
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12),
                            width: 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.55),
                              blurRadius: 48,
                              offset: const Offset(0, 24),
                            ),
                            BoxShadow(
                              color: BrandColors.primary.withValues(
                                alpha: 0.18,
                              ),
                              blurRadius: 64,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(23),
                          child: Material(
                            color: Colors.white,
                            child: isWide
                                ? IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Expanded(
                                          flex: 5,
                                          child: _buildBrandPanel(),
                                        ),
                                        Expanded(
                                          flex: 6,
                                          child: _buildLoginFormPanel(
                                            isWide: true,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _buildCompactHeader(),
                                      _buildLoginFormPanel(isWide: false),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAmbientGlow({required double size, required Color color}) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0.0)],
          ),
        ),
      ),
    );
  }

  Widget _buildBrandPanel() {
    final isConnected =
        widget.store.isLiveSyncConnected ||
        (widget.store.syncService.isFirebaseInitialized &&
            widget.store.lastSyncError == null &&
            widget.store.pendingSyncChanges == 0);
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0B0B0E), Color(0xFF161316), Color(0xFF2A0D10)],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _GridPatternPainter(cellSize: 36, opacity: 0.04),
              ),
            ),
          ),
          Positioned(
            top: -80,
            right: -80,
            child: _buildAmbientGlow(
              size: 260,
              color: BrandColors.primary.withValues(alpha: 0.22),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(36),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Official Star Global Ceramic Logo Showcase Plaque
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const StarGlobalLogo(
                        size: 72,
                        borderRadius: 10,
                        padding: EdgeInsets.zero,
                        showBorder: false,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'STAR GLOBAL',
                              style: TextStyle(
                                color: BrandColors.ink,
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Container(
                                  width: 16,
                                  height: 2,
                                  color: BrandColors.primary,
                                ),
                                const SizedBox(width: 6),
                                const Text(
                                  'CERAMIC',
                                  style: TextStyle(
                                    color: BrandColors.primary,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 3.0,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Container(
                                    height: 2,
                                    color: BrandColors.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            const Text(
                              'Enterprise ERP & POS Suite',
                              style: TextStyle(
                                color: BrandColors.textMuted,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),

                // Hero Headline
                const Text(
                  'Ceramic Showroom POS &\nInventory Control',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    height: 1.22,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Precision billing, tile box tracking, and inventory management crafted for Star Global Ceramic showrooms.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 13.5,
                    height: 1.55,
                  ),
                ),
                const SizedBox(height: 24),

                // Feature Cards
                _buildFeatureItem(
                  Icons.qr_code_2_rounded,
                  'Box & Sequential Labeling',
                  'Track multi-item ceramic boxes and print barcode tags.',
                ),
                const SizedBox(height: 12),
                _buildFeatureItem(
                  Icons.layers_rounded,
                  'Tile Location & Custom Packages',
                  'Manage rack locations, low-stock alerts, and bundle pricing.',
                ),
                const SizedBox(height: 12),
                _buildFeatureItem(
                  Icons.verified_user_rounded,
                  'Role-Based Return Approval',
                  'Cashier billing isolation with live Admin approval codes.',
                ),

                const Spacer(),
                const SizedBox(height: 24),

                // Bottom Status & Platform Row
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _buildSyncStatusPill(isConnected),
                    Text(
                      'Desktop • POS',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.48),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSyncStatusPill(bool isConnected) {
    final dotColor = isConnected
        ? const Color(0xFF4ADE80)
        : const Color(0xFFFBBF24);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dotColor,
              boxShadow: [
                BoxShadow(
                  color: dotColor.withValues(alpha: 0.65),
                  blurRadius: 8,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              widget.store.isCloudQuotaExceeded
                  ? 'Cloud Quota Limit (50k/day) — Local Ready'
                  : isConnected
                  ? 'Live Cloud Connected'
                  : 'Offline Mode — Auto-syncs when online',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.92),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeatureItem(IconData icon, String title, String subtitle) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.055),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: BrandColors.primary.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: BrandColors.primary.withValues(alpha: 0.34),
              ),
            ),
            child: Icon(icon, color: const Color(0xFFFCA5A5), size: 18),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                    letterSpacing: -0.1,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.68),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactHeader() {
    final isConnected =
        widget.store.isLiveSyncConnected ||
        (widget.store.syncService.isFirebaseInitialized &&
            widget.store.lastSyncError == null &&
            widget.store.pendingSyncChanges == 0);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0B0B0E), Color(0xFF2A0D10)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const StarGlobalLogo(
                size: 52,
                borderRadius: 12,
                padding: EdgeInsets.all(3),
                showBorder: false,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'STAR GLOBAL CERAMIC',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'ERP & POS • Windows • Web • Mobile',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildSyncStatusPill(isConnected),
        ],
      ),
    );
  }

  Widget _buildLoginFormPanel({required bool isWide}) {
    final isAdmin = _selectedRole == UserRole.admin;
    final emailLabel = isAdmin
        ? 'Admin Email Address'
        : 'Cashier Email Address';
    final emailHint = isAdmin ? 'admin@yourshop.com' : 'cashier@yourshop.com';

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 42 : 24,
        vertical: isWide ? 40 : 28,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: BrandColors.primarySoft,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: BrandColors.primaryBorder),
              ),
              child: const Text(
                'WORKSPACE ACCESS',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                  color: BrandColors.primary,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              widget.store.needsLocalSetup
                  ? 'Set up your offline shop'
                  : 'Sign in to your account',
              style: TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
                color: Color(0xFF111114),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.store.needsLocalSetup
                  ? 'Create your local administrator account. Your shop works without internet. Use a password with at least 6 characters.'
                  : 'Sign in with an account saved on this device to work offline.',
              style: TextStyle(
                fontSize: 13.5,
                color: Color(0xFF64748B),
                height: 1.45,
              ),
            ),
            if (widget.store.needsLocalSetup) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed:
                    (_isSubmitting || _isCloudConnecting) ? null : _connectExistingShop,
                icon: _isCloudConnecting
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_download_outlined, size: 17),
                label: Text(
                  _isCloudConnecting
                      ? 'Syncing shop from cloud...'
                      : 'Already have a shop? Sync from Cloud',
                ),
              ),
            ],
            const SizedBox(height: 24),
            // Role Selection Cards
            const Text(
              'WORKSPACE ROLE',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
                color: Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(
                  child: _buildRoleCard(
                    role: UserRole.admin,
                    icon: Icons.admin_panel_settings_rounded,
                    title: 'Admin Panel',
                    subtitle: 'Full Control',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildRoleCard(
                    role: UserRole.cashier,
                    icon: Icons.point_of_sale_rounded,
                    title: 'Cashier POS',
                    subtitle: 'Billing Only',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),

            if (_canUsePinLogin) ...[
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F4F5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() {
                          _usePinLogin = false;
                          _authError = null;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: !_usePinLogin
                                ? Colors.white
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Email & Password',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: !_usePinLogin
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: !_usePinLogin
                                  ? const Color(0xFF111114)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() {
                          _usePinLogin = true;
                          _authError = null;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: _usePinLogin
                                ? Colors.white
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Quick PIN Login',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: _usePinLogin
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: _usePinLogin
                                  ? BrandColors.primary
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],

            if (_canUsePinLogin && _usePinLogin) ...[
              _buildFieldLabel('Staff / Admin Quick PIN (4-8 digits)'),
              const SizedBox(height: 7),
              TextFormField(
                controller: _pinCtrl,
                focusNode: _pinFocusNode,
                autofocus: true,
                obscureText: _obscurePin,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(8),
                ],
                onChanged: (_) {
                  if (_authError != null) {
                    setState(() => _authError = null);
                  }
                },
                onFieldSubmitted: (_) => _handleLogin(),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2.0,
                  color: Color(0xFF111114),
                ),
                decoration: _inputDecoration(
                  hintText: 'Use PC Numpad or tap numbers + Enter',
                  prefixIcon: Icons.dialpad_rounded,
                  suffixIcon: IconButton(
                    tooltip: _obscurePin ? 'Show PIN' : 'Hide PIN',
                    icon: Icon(
                      _obscurePin
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 20,
                      color: const Color(0xFF64748B),
                    ),
                    onPressed: () {
                      setState(() => _obscurePin = !_obscurePin);
                    },
                  ),
                ),
                validator: (value) {
                  final trimmed = value?.trim() ?? '';
                  if (!RegExp(r'^\d{4,8}$').hasMatch(trimmed)) {
                    return 'Enter your 4 to 8 digit staff or admin PIN';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              PinNumberPad(
                controller: _pinCtrl,
                inputFocusNode: _pinFocusNode,
                enabled: !_isSubmitting,
                buttonHeight: 44,
                onChanged: () => setState(() => _authError = null),
                onSubmit: _isSubmitting ? null : _handleLogin,
              ),
            ] else ...[
            // Email Field
            _buildFieldLabel(emailLabel),
            const SizedBox(height: 7),
            TextFormField(
              controller: _usernameCtrl,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Color(0xFF111114),
              ),
              decoration: _inputDecoration(
                hintText: emailHint,
                prefixIcon: Icons.email_outlined,
              ),
              validator: (value) {
                final trimmed = value?.trim() ?? '';
                if (trimmed.isEmpty) {
                  return 'Please enter your email address';
                }
                if (trimmed.toLowerCase() != 'mainadmin@gmail.com' &&
                    (!trimmed.contains('@') || !trimmed.contains('.'))) {
                  return 'Please enter a valid email address';
                }
                return null;
              },
            ),
            const SizedBox(height: 18),

            // Password Field
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildFieldLabel('Password'),
                TextButton(
                  onPressed: _isSubmitting ? null : _showForgotPasswordDialog,
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Forgot password?',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: BrandColors.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            TextFormField(
              controller: _passwordCtrl,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              onFieldSubmitted: (_) => _handleLogin(),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Color(0xFF111114),
              ),
              decoration: _inputDecoration(
                hintText: 'Enter your password',
                prefixIcon: Icons.lock_outline_rounded,
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 20,
                    color: const Color(0xFF64748B),
                  ),
                  onPressed: () {
                    setState(() => _obscurePassword = !_obscurePassword);
                  },
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter your password';
                }
                if (widget.store.needsLocalSetup &&
                    !widget.store.allowsDemoLogin &&
                    value.length < 6) {
                  return 'Password must be at least 6 characters';
                }
                return null;
              },
            ),
            ],
            if (_authError != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: Color(0xFFDC2626),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _authError!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF991B1B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),

            // Primary Submit CTA Button
            _buildSubmitButton(isAdmin),
            const SizedBox(height: 20),

            const Divider(color: Color(0xFFF4F4F5), height: 1),
            const SizedBox(height: 14),
            const Row(
              children: [
                Icon(Icons.shield_outlined, size: 15, color: Color(0xFF94A3B8)),
                SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'Offline-capable session • Protected role-based access',
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFieldLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: Color(0xFF334155),
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hintText,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) {
    const borderRadius = BorderRadius.all(Radius.circular(12));
    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(
        color: Color(0xFF94A3B8),
        fontSize: 13.5,
        fontWeight: FontWeight.w400,
      ),
      prefixIcon: Icon(prefixIcon, size: 20, color: const Color(0xFF64748B)),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: const Color(0xFFF7F7F8),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: const OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: Color(0xFFE4E4E7)),
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: Color(0xFFE4E4E7)),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: BrandColors.primary, width: 1.8),
      ),
      errorBorder: const OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: Color(0xFFDC2626)),
      ),
      focusedErrorBorder: const OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: Color(0xFFDC2626), width: 1.8),
      ),
    );
  }

  Widget _buildSubmitButton(bool isAdmin) {
    return Container(
      width: double.infinity,
      height: 50,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: _isSubmitting
              ? [const Color(0xFF71717A), const Color(0xFF71717A)]
              : const [BrandColors.primaryDark, BrandColors.primary],
        ),
        boxShadow: _isSubmitting
            ? null
            : [
                BoxShadow(
                  color: BrandColors.primary.withValues(alpha: 0.30),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _isSubmitting ? null : _handleLogin,
          borderRadius: BorderRadius.circular(12),
          child: Center(
            child: _isSubmitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.login_rounded,
                        size: 20,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          widget.store.needsLocalSetup &&
                                  isAdmin &&
                                  !_usePinLogin
                              ? 'Create local administrator'
                              : isAdmin
                              ? 'Sign in to Admin Panel'
                              : 'Sign in to Cashier POS',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            letterSpacing: 0.1,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildRoleCard({
    required UserRole role,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final isSelected = _selectedRole == role;
    return InkWell(
      onTap:
          _isSubmitting ||
              (widget.store.needsLocalSetup &&
                  !widget.store.allowsDemoLogin &&
                  role == UserRole.cashier)
          ? null
          : () => setState(() => _selectedRole = role),
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
        decoration: BoxDecoration(
          color: isSelected ? BrandColors.primarySoft : BrandColors.canvas,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? BrandColors.primary : BrandColors.border,
            width: isSelected ? 1.6 : 1.0,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: BrandColors.primary.withValues(alpha: 0.12),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: isSelected
                    ? BrandColors.primary
                    : BrandColors.border.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                size: 19,
                color: isSelected ? Colors.white : BrandColors.inkSecondary,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: isSelected
                          ? BrandColors.primaryDark
                          : BrandColors.ink,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: BrandColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              const Icon(
                Icons.check_circle_rounded,
                size: 17,
                color: BrandColors.primary,
              ),
          ],
        ),
      ),
    );
  }
}

class _GridPatternPainter extends CustomPainter {
  final double cellSize;
  final double opacity;

  const _GridPatternPainter({required this.cellSize, required this.opacity});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: opacity)
      ..strokeWidth = 1.0;

    for (double x = 0; x <= size.width; x += cellSize) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y <= size.height; y += cellSize) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_GridPatternPainter oldDelegate) =>
      oldDelegate.cellSize != cellSize || oldDelegate.opacity != opacity;
}
