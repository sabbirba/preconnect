part of 'package:preconnect/pages/bus.dart';

class _OutboundTripsCard extends StatelessWidget {
  const _OutboundTripsCard({required this.outbound});

  final _BusOutbound outbound;

  @override
  Widget build(BuildContext context) {
    final hasFirst = outbound.firstOutbound.isNotEmpty;
    final hasSecond = outbound.secondOutbound.isNotEmpty;
    return _BusSectionFrame(
      title: 'Outbound Drop-offs',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasFirst)
            _TripGroupPanel(
              title: '1st Outbound',
              entries: outbound.firstOutbound,
            ),
          if (hasFirst && hasSecond) const Gap(10),
          if (hasSecond)
            _TripGroupPanel(
              title: '2nd Outbound',
              entries: outbound.secondOutbound,
            ),
          if (!hasFirst && !hasSecond)
            const _BusSectionEmptyText('No outbound drop-off data available.'),
        ],
      ),
    );
  }
}

class _FareCard extends StatelessWidget {
  const _FareCard({required this.fares});

  final List<_BusFare> fares;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    return _BusSectionFrame(
      title: 'Fare',
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, fare) in fares.indexed) ...[
              if (index > 0) const _BusDivider(),
              Text(
                fareLabel(fare.routeGroup),
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Gap(8),
              Row(
                children: [
                  Expanded(
                    child: _FareValue(
                      label: 'One Way',
                      value: fare.amountPerTrip,
                    ),
                  ),
                  const Gap(12),
                  Expanded(
                    child: _FareValue(
                      label: 'Round Trip',
                      value: fare.roundTrip,
                    ),
                  ),
                ],
              ),
            ],
            if (fares.isEmpty)
              const _BusSectionEmptyText('No fare data available.'),
          ],
        ),
      ),
    );
  }
}

class _FareValue extends StatelessWidget {
  const _FareValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: AppPalette.textSecondary(context),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const Gap(2),
        Text(
          value.trim().isEmpty ? '-' : value,
          style: TextStyle(
            color: AppPalette.textPrimary(context),
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _ContactsCard extends StatelessWidget {
  const _ContactsCard({required this.contacts});

  final List<_BusContact> contacts;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    return _BusSectionFrame(
      title: 'Transport Contacts',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, contact) in contacts.indexed) ...[
            if (index > 0) const Gap(10),
            AppCard(
              padding: EdgeInsets.fromLTRB(
                14,
                14,
                14,
                contact.email.isNotEmpty ? 6 : 14,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    contact.name,
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (contact.role.isNotEmpty) ...[
                    const Gap(4),
                    Text(
                      contact.role,
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  if (contact.email.isNotEmpty) ...[
                    const Gap(6),
                    _BusActionRow(
                      icon: Icons.mail_outline_rounded,
                      label: contact.email,
                      onTap: () => openMailComposer(context, contact.email),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (contacts.isEmpty)
            const _BusSectionEmptyText('No contact data available.'),
        ],
      ),
    );
  }
}

class _GeneralInstructionsCard extends StatelessWidget {
  const _GeneralInstructionsCard({required this.instructions});

  final List<String> instructions;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    return _BusSectionFrame(
      title: 'General Instructions',
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, line) in instructions.indexed) ...[
              if (index > 0) const Gap(10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(
                      '${index + 1}.',
                      style: const TextStyle(
                        color: AppPalette.primary,
                        fontSize: 14,
                        height: 1.4,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      line,
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 14,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (instructions.isEmpty)
              const _BusSectionEmptyText('No instruction data available.'),
          ],
        ),
      ),
    );
  }
}

class _TripGroupPanel extends StatelessWidget {
  const _TripGroupPanel({required this.title, required this.entries});

  final String title;
  final List<_BusDropoffEntry> entries;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Gap(6),
          for (final entry in entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      entry.code.isEmpty
                          ? entry.route
                          : '${entry.route} (${entry.code})',
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const Gap(12),
                  Text(
                    entry.time,
                    style: TextStyle(
                      color: textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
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

class _BusActionRow extends StatelessWidget {
  const _BusActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            AppIcon(icon, size: 18, color: AppPalette.primary),
            const Gap(10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: AppPalette.textPrimary(context),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BusDivider extends StatelessWidget {
  const _BusDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Divider(
        height: 1,
        thickness: 1,
        color: AppPalette.textSecondary(context).withValues(alpha: 0.14),
      ),
    );
  }
}

class _BusSectionFrame extends StatelessWidget {
  const _BusSectionFrame({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 10),
          child: AppSectionTitle(title: title),
        ),
        child,
      ],
    );
  }
}

class _BusSectionEmptyText extends StatelessWidget {
  const _BusSectionEmptyText(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Text(
      message,
      style: TextStyle(color: AppPalette.textSecondary(context), fontSize: 13),
    );
  }
}
