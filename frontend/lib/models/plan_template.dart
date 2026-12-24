class PlanTemplate {
  final String id;
  final String name;
  final String description;
  final String sourcePlanId;
  final String destination;
  final String ownerId;
  final String ownerName;
  final String type;
  final String timeZone;
  final double price;
  final DateTime? startDate;
  final DateTime? endDate;

  const PlanTemplate({
    required this.id,
    required this.name,
    this.description = '',
    this.sourcePlanId = '',
    this.destination = '',
    this.ownerId = '',
    this.ownerName = '',
    this.type = 'trip',
    this.timeZone = '',
    this.price = 0,
    this.startDate,
    this.endDate,
  });

  /// Inclusive day count from the saved plan dates, clamped to the publish form.
  int get tripLengthDays {
    final start = startDate;
    final end = endDate;
    if (start == null || end == null) return 1;
    var days = end.toUtc().difference(start.toUtc()).inDays + 1;
    if (days < 1) return 1;
    if (days > 60) return 60;
    return days;
  }

  factory PlanTemplate.fromJson(Map<String, dynamic> json) {
    final id = json['_id'] ?? json['id'];
    final price = json['price'];
    return PlanTemplate(
      id: id == null ? '' : id.toString(),
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      sourcePlanId: (json['sourcePlanId'] ?? '').toString(),
      destination: (json['destination'] ?? '').toString(),
      ownerId: (json['ownerId'] ?? '').toString(),
      ownerName: (json['ownerName'] ?? json['creatorName'] ?? '').toString(),
      type: (json['type'] ?? 'trip').toString(),
      timeZone: (json['timeZone'] ?? '').toString(),
      price: price is num ? price.toDouble() : 0,
      startDate: _date(json['startDate']),
      endDate: _date(json['endDate']),
    );
  }
}

class TemplateReviewLink {
  final String id;
  final String activityName;
  final String linkName;
  final String linkUrl;
  final bool planLevel;

  const TemplateReviewLink({
    required this.id,
    this.activityName = '',
    this.linkName = '',
    this.linkUrl = '',
    this.planLevel = false,
  });

  factory TemplateReviewLink.fromJson(Map<String, dynamic> json) {
    return TemplateReviewLink(
      id: (json['id'] ?? '').toString(),
      activityName: (json['activityName'] ?? '').toString(),
      linkName: (json['linkName'] ?? '').toString(),
      linkUrl: (json['linkUrl'] ?? '').toString(),
      planLevel: json['planLevel'] == true,
    );
  }
}

class TemplateReviewAttachment {
  final String id;
  final String activityName;
  final String filename;
  final bool planLevel;

  const TemplateReviewAttachment({
    required this.id,
    this.activityName = '',
    this.filename = '',
    this.planLevel = false,
  });

  factory TemplateReviewAttachment.fromJson(Map<String, dynamic> json) {
    return TemplateReviewAttachment(
      id: (json['id'] ?? '').toString(),
      activityName: (json['activityName'] ?? '').toString(),
      filename: (json['filename'] ?? '').toString(),
      planLevel: json['planLevel'] == true,
    );
  }
}

class TemplateSaveReview {
  final bool hasTitleImage;
  final String? existingTemplateId;
  final String existingTemplateName;
  final List<TemplateReviewLink> links;
  final List<TemplateReviewAttachment> attachments;

  const TemplateSaveReview({
    this.hasTitleImage = false,
    this.existingTemplateId,
    this.existingTemplateName = '',
    this.links = const [],
    this.attachments = const [],
  });

  factory TemplateSaveReview.fromJson(Map<String, dynamic> json) {
    final existing = json['existingTemplate'];
    final links = json['links'];
    final attachments = json['attachments'];
    return TemplateSaveReview(
      hasTitleImage: json['hasTitleImage'] == true,
      existingTemplateId: existing is Map
          ? (existing['id'] ?? existing['_id'] ?? '').toString()
          : null,
      existingTemplateName: existing is Map
          ? (existing['name'] ?? '').toString()
          : '',
      links: links is List
          ? [
              for (final row in links)
                if (row is Map)
                  TemplateReviewLink.fromJson(Map<String, dynamic>.from(row)),
            ]
          : const [],
      attachments: attachments is List
          ? [
              for (final row in attachments)
                if (row is Map)
                  TemplateReviewAttachment.fromJson(
                    Map<String, dynamic>.from(row),
                  ),
            ]
          : const [],
    );
  }
}

DateTime? _date(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  return DateTime.tryParse(value);
}
