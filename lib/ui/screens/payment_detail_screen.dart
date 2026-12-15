import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';
import 'package:rawang_melodies/data/remote/album_purchase_service.dart';
import 'package:rawang_melodies/ui/screens/auth/login_screen.dart';
import 'package:rawang_melodies/viewmodels/auth_view_model.dart';

class PaymentDetailScreen extends StatefulWidget {
  final AlbumEntity album;

  const PaymentDetailScreen({super.key, required this.album});

  @override
  State<PaymentDetailScreen> createState() => _PaymentDetailScreenState();
}

class _PaymentDetailScreenState extends State<PaymentDetailScreen> {
  final ScrollController _scrollController = ScrollController(
    keepScrollOffset: false,
  );

  AlbumPurchaseEntity? _latestPurchase;
  Uint8List? _screenshotBytes;
  String? _screenshotName;
  String? _error;
  bool _isLoadingStatus = true;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    final auth = context.read<AuthViewModel>();
    if (!auth.isLoggedIn) {
      if (mounted) setState(() => _isLoadingStatus = false);
      return;
    }
    try {
      final items = await AlbumPurchaseService.fetchMine(
        albumId: widget.album.id,
      );
      await auth.refreshCurrentUser();
      if (!mounted) return;
      setState(() {
        _latestPurchase = items.isEmpty ? null : items.first;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_isSessionExpired(e)) {
        await auth.logout();
        if (!mounted) return;
        setState(() {
          _latestPurchase = null;
          _error = null;
        });
        return;
      }
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isLoadingStatus = false);
    }
  }

  Future<void> _pickScreenshot() async {
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file == null) return;
    try {
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _screenshotBytes = bytes;
        _screenshotName = file.name;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not read the selected image.');
    }
  }

  Future<void> _submit() async {
    final auth = context.read<AuthViewModel>();
    final bytes = _screenshotBytes;
    if (bytes == null) {
      setState(() => _error = 'Choose a payment screenshot first.');
      return;
    }
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      final purchase = await AlbumPurchaseService.submit(
        albumId: widget.album.id,
        bytes: bytes,
        filename: _screenshotName ?? 'payment-screenshot.png',
      );
      if (!mounted) return;
      setState(() {
        _latestPurchase = purchase;
        _screenshotBytes = null;
        _screenshotName = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Screenshot ကိုပို့ပြီးပါပြီ။ Rvwang Melodies မှအတည်ပြုပေးမည်ကိုစောင့်ပါ',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      if (_isSessionExpired(e)) {
        await auth.logout();
        if (!mounted) return;
        setState(() => _error = null);
        return;
      }
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  bool _isSessionExpired(Object error) =>
      error.toString().contains(AlbumPurchaseService.sessionExpiredMessage);

  Future<void> _openLogin() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LoginScreen(
          onLoginSuccess: () => Navigator.of(context).pop(),
          onGuest: () => Navigator.of(context).pop(),
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _isLoadingStatus = true);
    await _loadStatus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final album = widget.album;
    final auth = context.watch<AuthViewModel>();
    final user = auth.currentUser;
    final ownsAlbum =
        (user?.hasPurchasedAlbum(album.id) ?? false) ||
        (_latestPurchase?.isApproved ?? false);
    final pending = _latestPurchase?.isPending ?? false;
    final rejected = _latestPurchase?.isRejected ?? false;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Album Purchase'),
        backgroundColor: theme.scaffoldBackgroundColor,
        foregroundColor: theme.colorScheme.onSurface,
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _loadStatus,
        child: ListView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            _AlbumSummary(album: album),
            const SizedBox(height: 20),
            if (ownsAlbum)
              _StatusBanner(
                icon: Icons.verified,
                color: Colors.green.shade700,
                title: 'Album purchased',
                message:
                    'This album is permanently unlocked for your account. Enjoy every song.',
              )
            else if (pending)
              _StatusBanner(
                icon: Icons.hourglass_top,
                color: Colors.orange.shade800,
                title: 'စောင့်ဆိုင်းရန်',
                message:
                    'ငွေပေးချယ်မှု စစ်ဆေးနေပါသဖြင့် ခဏစောင့်ပြီး ပြန်ဝင်ပေးပါ။',
              )
            else if (rejected)
              _StatusBanner(
                icon: Icons.error_outline,
                color: Colors.red.shade700,
                title: 'Payment could not be verified',
                message: _latestPurchase?.reviewNote.isNotEmpty == true
                    ? _latestPurchase!.reviewNote
                    : 'Please check the screenshot and submit a new payment proof.',
              ),
            if (!ownsAlbum && !pending) ...[
              const SizedBox(height: 4),
              _SectionTitle('ဝယ်ယူရန် Scan ဖတ်ပါ'),
              const SizedBox(height: 10),
              _QrCard(),
              const SizedBox(height: 24),
              _PurchaseFormCard(
                album: album,
                loggedIn: auth.isLoggedIn,
                priceConfigured: album.price > 0,
                isLoadingStatus: _isLoadingStatus,
                isSubmitting: _isSubmitting,
                screenshotBytes: _screenshotBytes,
                screenshotName: _screenshotName,
                error: _error,
                onPickScreenshot: _pickScreenshot,
                onSubmit: _submit,
                onLogin: _openLogin,
              ),
            ] else if (_latestPurchase != null) ...[
              const SizedBox(height: 16),
              _PurchaseHistory(purchase: _latestPurchase!),
            ],
            if (ownsAlbum && _error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AlbumSummary extends StatelessWidget {
  final AlbumEntity album;

  const _AlbumSummary({required this.album});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: const Color(0xFFF5A623).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.workspace_premium,
              color: Color(0xFFF5A623),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  album.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  album.ownerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'One-time purchase - ${album.price.toStringAsFixed(0)} MMK',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: theme.colorScheme.onSurface,
      ),
    );
  }
}

class _QrCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Image.asset(
            'assets/qrcodes/qr-code.png',
            height: 260,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const SizedBox(
              height: 220,
              child: Center(
                child: Text(
                  'QR code image not found.\nAdd assets/qrcodes/qr-code.png',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'KBZ Pay',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            '09954395321',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const Text(
            'Rvwang Melodies',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ],
      ),
    );
  }
}

class _PurchaseFormCard extends StatelessWidget {
  final AlbumEntity album;
  final bool loggedIn;
  final bool priceConfigured;
  final bool isLoadingStatus;
  final bool isSubmitting;
  final Uint8List? screenshotBytes;
  final String? screenshotName;
  final String? error;
  final Future<void> Function() onPickScreenshot;
  final Future<void> Function() onSubmit;
  final Future<void> Function() onLogin;

  const _PurchaseFormCard({
    required this.album,
    required this.loggedIn,
    required this.priceConfigured,
    required this.isLoadingStatus,
    required this.isSubmitting,
    required this.screenshotBytes,
    required this.screenshotName,
    required this.error,
    required this.onPickScreenshot,
    required this.onSubmit,
    required this.onLogin,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'How to complete your purchase',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 14),
          const _PaymentStep(
            number: 1,
            text:
                'QR Code အား scan ဖတ်၍ ငွေလွှဲပါ။ ( kbz pay ဖြင့်ငွေလွှဲရန်အဆင်မပြေသူများနှင့် တစ်ခြားနည်းလမ်းဖြင့် ပေးချယ်လိုသူများ "Rvwang Melodies" facebook page သို့တိုက်ရိုက်ဆက်သွယ် မေးမြန်းနိုင်သည်။)',
          ),
          const _PaymentStep(
            number: 2,
            text: 'ငွေလွှဲထားသော သက်သေ screenshot ကိုသိမ်းထားပါ။',
          ),
          const _PaymentStep(
            number: 3,
            text: 'Screenshot အား အောက်တွင်ရှိသော form မှတစ်ဆင့် upload တင်ပါ။',
          ),
          const _PaymentStep(
            number: 4,
            text:
                'တင်ထားသော screenshot ကို admin မှ စစ်ဆေးမည်ဖြစ်ပြီး ၂၄ နာရီအတွင်းအတည်ပြုပေးမည်ဖြစ်သည်။ အတည်ပြုခံရပြီးလျှင် သီချင်းများ စတင်နားဆင်လို့ရမှာဖြစ်ပါသည်။',
            isLast: true,
          ),
          const SizedBox(height: 18),
          Divider(color: theme.colorScheme.onSurface.withValues(alpha: 0.08)),
          const SizedBox(height: 14),
          if (!loggedIn)
            _LoginPrompt(onLogin: onLogin)
          else if (!priceConfigured)
            Text(
              'This album price has not been configured yet. Please contact support.',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.error),
            )
          else ...[
            TextFormField(
              initialValue: album.title,
              readOnly: true,
              decoration: const InputDecoration(
                labelText: 'Album',
                prefixIcon: Icon(Icons.album),
              ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              initialValue: '${album.price.toStringAsFixed(0)} MMK',
              readOnly: true,
              decoration: const InputDecoration(
                labelText: 'Amount',
                prefixIcon: Icon(Icons.payments_outlined),
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: isSubmitting ? null : onPickScreenshot,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(
                screenshotBytes == null
                    ? 'Choose payment screenshot'
                    : 'Change screenshot',
              ),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            if (screenshotBytes != null) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: double.infinity,
                  height: 180,
                  color: theme.colorScheme.surfaceContainerHighest,
                  child: Image.memory(screenshotBytes!, fit: BoxFit.contain),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                screenshotName ?? 'Payment screenshot',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(
                error!,
                style: TextStyle(fontSize: 12, color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: isSubmitting || isLoadingStatus ? null : onSubmit,
              icon: isSubmitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.upload_file),
              label: const Text('Submit payment screenshot'),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LoginPrompt extends StatelessWidget {
  final Future<void> Function() onLogin;

  const _LoginPrompt({required this.onLogin});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sign in to upload your payment screenshot and unlock this album.',
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          onPressed: onLogin,
          icon: const Icon(Icons.login),
          label: const Text('Sign in to purchase'),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String message;

  const _StatusBanner({
    required this.icon,
    required this.color,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PurchaseHistory extends StatelessWidget {
  final AlbumPurchaseEntity purchase;

  const _PurchaseHistory({required this.purchase});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = purchase.createdAt;
    final dateText =
        '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Latest submission',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${purchase.albumTitle} - ${purchase.amount.toStringAsFixed(0)} MMK',
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            'Submitted $dateText - ${purchase.status.toUpperCase()}',
            style: TextStyle(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentStep extends StatelessWidget {
  final int number;
  final String text;
  final bool isLast;

  const _PaymentStep({
    required this.number,
    required this.text,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
