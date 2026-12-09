import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../services/whatsapp_service.dart';

class WhatsAppAssistantScreen extends StatefulWidget {
  final String initialPhone;
  final String? businessProfileId;
  final bool skipInitialFetch;

  const WhatsAppAssistantScreen({
    super.key,
    this.initialPhone = '',
    this.businessProfileId,
    this.skipInitialFetch = false,
  });

  @override
  State<WhatsAppAssistantScreen> createState() => _WhatsAppAssistantScreenState();
}

class _WhatsAppAssistantScreenState extends State<WhatsAppAssistantScreen> {
  final TextEditingController _phoneController = TextEditingController();
  WhatsAppLinkState? _state;
  String _selectedFormat = 'ask';
  bool _loading = false;
  bool _saving = false;
  String? _noticeMessage;
  bool _noticeOk = true;

  @override
  void initState() {
    super.initState();
    _phoneController.text = widget.initialPhone;
    if (!widget.skipInitialFetch) {
      _loadStatus();
    }
  }

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    setState(() => _loading = true);
    try {
      final res = await WhatsAppService.getLinkStatus();
      if (!mounted) return;
      if (res != null) {
        setState(() {
          _state = res;
          if (res.link != null) {
            _selectedFormat = res.link!.preferredFormat;
            if (res.link!.phoneDisplay.isNotEmpty) {
              _phoneController.text = res.link!.phoneDisplay;
            }
          }
        });
      }
    } catch (_) {
      // ignore transient offline state
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _generateCode() async {
    final phone = _phoneController.text.trim();
    if (phone.isEmpty) {
      setState(() {
        _noticeOk = false;
        _noticeMessage = 'Enter your WhatsApp phone number first.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _noticeMessage = null;
    });

    try {
      final res = await WhatsAppService.requestLinkCode(
        phone: phone,
        businessProfileId: widget.businessProfileId,
        preferredFormat: _selectedFormat,
      );
      if (!mounted) return;
      setState(() {
        _state = res;
        if (res.link?.phoneDisplay.isNotEmpty == true) {
          _phoneController.text = res.link!.phoneDisplay;
        }
        _noticeOk = true;
        _noticeMessage =
            'Verification code generated! Send the LINK code to our WhatsApp bot to verify.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _noticeOk = false;
        _noticeMessage = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _updateFormat(String nextFormat) async {
    setState(() => _selectedFormat = nextFormat);
    if (_state?.link == null) return;

    setState(() {
      _saving = true;
      _noticeMessage = null;
    });
    try {
      await WhatsAppService.updatePreferredFormat(nextFormat);
      if (!mounted) return;
      setState(() {
        _noticeOk = true;
        _noticeMessage = nextFormat == 'image'
            ? 'Default format set to Image (PNG).'
            : nextFormat == 'pdf'
                ? 'Default format set to PDF Document.'
                : 'Bot will ask PDF or Image on every invoice & receipt.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _noticeOk = false;
        _noticeMessage = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _unlink() async {
    setState(() {
      _saving = true;
      _noticeMessage = null;
    });
    try {
      await WhatsAppService.unlinkAccount();
      await _loadStatus();
      if (!mounted) return;
      setState(() {
        _noticeOk = true;
        _noticeMessage = 'WhatsApp Assistant unlinked from this account.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _noticeOk = false;
        _noticeMessage = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = _state?.link;
    final isVerified = link?.isVerified == true;
    final pendingCode = link?.pendingCode;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          'WhatsApp Assistant',
          style: GoogleFonts.figtree(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        actions: [
          IconButton(
            onPressed: _loading ? null : _loadStatus,
            tooltip: 'Refresh status',
            icon: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded, color: AppColors.ink),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppTheme.screenPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Status Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppTheme.cardPadding),
                decoration: AppTheme.flatCard(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: AppColors.primaryTint,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.primaryTintBorder),
                          ),
                          child: const Icon(
                            Icons.chat_rounded,
                            color: AppColors.primaryDeep,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'WhatsApp Invoice Bot',
                                style: GoogleFonts.figtree(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              _StatusBadge(
                                label: isVerified
                                    ? 'Verified & Active'
                                    : (pendingCode != null && pendingCode.isNotEmpty)
                                        ? 'Pending Verification'
                                        : 'Not Linked',
                                bgColor: isVerified
                                    ? AppColors.primaryTint
                                    : (pendingCode != null && pendingCode.isNotEmpty)
                                        ? AppColors.warningTint
                                        : AppColors.surfaceMuted,
                                textColor: isVerified
                                    ? AppColors.primaryDeep
                                    : (pendingCode != null && pendingCode.isNotEmpty)
                                        ? AppColors.warningDark
                                        : AppColors.muted,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Send a text or voice note on WhatsApp to generate branded PDF/Image invoices, forward payment links, and confirm customer payments into receipts.',
                      style: GoogleFonts.figtree(
                        fontSize: 13.5,
                        height: 1.45,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTheme.cardGap),

              // Link Phone Form Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppTheme.cardPadding),
                decoration: AppTheme.flatCard(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your WhatsApp Number',
                      style: GoogleFonts.figtree(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        hintText: '+234 803 123 4567',
                        filled: true,
                        fillColor: AppColors.background,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _saving ? null : _generateCode,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                          icon: const Icon(Icons.link_rounded, size: 18),
                          label: Text(
                            _saving
                                ? 'Generating...'
                                : isVerified
                                    ? 'Relink / Update'
                                    : 'Generate Link Code',
                            style: GoogleFonts.figtree(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (isVerified)
                          OutlinedButton(
                            onPressed: _saving ? null : _unlink,
                            style: OutlinedButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              side: const BorderSide(color: AppColors.border),
                            ),
                            child: Text(
                              'Unlink',
                              style: GoogleFonts.figtree(
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              if (pendingCode != null && pendingCode.isNotEmpty) ...[
                const SizedBox(height: AppTheme.cardGap),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppTheme.cardPadding),
                  decoration: BoxDecoration(
                    color: AppColors.primaryTint,
                    borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                    border: Border.all(color: AppColors.primaryTintBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Step 2: Send Verification Code on WhatsApp',
                        style: GoogleFonts.figtree(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _state?.botPhoneDisplay != null
                            ? 'Send from ${link?.phoneDisplay ?? ''} to InvoiceNaija Bot (${_state!.botPhoneDisplay}) within 30 minutes:'
                            : 'Send this code on WhatsApp within 30 minutes:',
                        style: GoogleFonts.figtree(fontSize: 12.5, color: AppColors.inkSoft),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              'LINK $pendingCode',
                              style: GoogleFonts.figtree(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primaryDeep,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: 'LINK $pendingCode'));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Verification code copied')),
                              );
                            },
                            icon: const Icon(Icons.copy_rounded, size: 16),
                            label: const Text('Copy'),
                          ),
                        ],
                      ),
                      if (_state?.waMeUrl != null) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: () => AppConstants.launchExternalUrl(_state!.waMeUrl!),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryDeep,
                              foregroundColor: AppColors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                            icon: const Icon(Icons.open_in_new_rounded, size: 18),
                            label: Text(
                              'Open WhatsApp & Send Verification',
                              style: GoogleFonts.figtree(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],

              if (isVerified && _state?.botPhone != null) ...[
                const SizedBox(height: AppTheme.cardGap),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppTheme.cardPadding),
                  decoration: AppTheme.flatCard(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Connected Number: ${link?.phoneDisplay ?? ''}',
                        style: GoogleFonts.figtree(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      if (_state?.botPhoneDisplay != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Bot Number: ${_state!.botPhoneDisplay}',
                          style: GoogleFonts.figtree(fontSize: 13, color: AppColors.muted),
                        ),
                      ],
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () => AppConstants.launchExternalUrl(
                            'https://wa.me/${_state!.botPhone}?text=${Uri.encodeComponent('HELP')}',
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                          icon: const Icon(Icons.chat_rounded, size: 18),
                          label: Text(
                            'Chat with InvoiceNaija Bot',
                            style: GoogleFonts.figtree(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: AppTheme.cardGap),
              // Delivery Format Selector
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppTheme.cardPadding),
                decoration: AppTheme.flatCard(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Default WhatsApp File Format',
                      style: GoogleFonts.figtree(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Choose whether the bot asks with buttons or sends PDF / Image automatically.',
                      style: GoogleFonts.figtree(fontSize: 12.5, color: AppColors.muted),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _FormatChip(
                          label: 'Ask Each Time',
                          selected: _selectedFormat == 'ask',
                          onTap: _saving ? null : () => _updateFormat('ask'),
                        ),
                        _FormatChip(
                          label: 'PDF Document',
                          selected: _selectedFormat == 'pdf',
                          onTap: _saving ? null : () => _updateFormat('pdf'),
                        ),
                        _FormatChip(
                          label: 'Image (PNG)',
                          selected: _selectedFormat == 'image',
                          onTap: _saving ? null : () => _updateFormat('image'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (_noticeMessage != null) ...[
                const SizedBox(height: AppTheme.cardGap),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _noticeOk ? AppColors.primaryTint : AppColors.dangerTint,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _noticeOk ? AppColors.primaryTintBorder : AppColors.dangerBorder,
                    ),
                  ),
                  child: Text(
                    _noticeMessage!,
                    style: GoogleFonts.figtree(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _noticeOk ? AppColors.primaryDeep : AppColors.dangerDark,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: AppTheme.cardGap),
              // Quick Examples Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppTheme.cardPadding),
                decoration: AppTheme.flatCard(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Quick Commands & Voice Notes',
                      style: GoogleFonts.figtree(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _ExampleRow(
                      icon: Icons.send_rounded,
                      title: 'Create Invoice (Text or Voice)',
                      body: '"Invoice Ada 08031234567: Website design 50k, Hosting x2 15k"',
                    ),
                    const SizedBox(height: 10),
                    _ExampleRow(
                      icon: Icons.image_rounded,
                      title: 'Switch Image or PDF Anytime',
                      body: 'Tap "Send as PDF" / "Send as Image" or reply "IMAGE INV-2026-0061"',
                    ),
                    const SizedBox(height: 10),
                    _ExampleRow(
                      icon: Icons.verified_outlined,
                      title: 'Confirm Payment & Receipt',
                      body: 'Reply "PAID INV-2026-0061" to issue an official Receipt PDF or Image',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final Color bgColor;
  final Color textColor;

  const _StatusBadge({
    required this.label,
    required this.bgColor,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: GoogleFonts.figtree(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }
}

class _FormatChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const _FormatChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.background,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.figtree(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? AppColors.white : AppColors.inkSoft,
          ),
        ),
      ),
    );
  }
}

class _ExampleRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;

  const _ExampleRow({
    required this.icon,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.primaryDeep),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.figtree(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: GoogleFonts.figtree(fontSize: 12.5, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
