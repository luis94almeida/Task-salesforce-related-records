public with sharing class RelatedRecordsController {

    private static final Integer DEFAULT_PAGE_SIZE = 50;
    private static final Integer MAX_PAGE_SIZE = 100;

    private static final Set<String> ALLOWED_SORT_FIELDS =
        new Set<String>{ 'Name', 'Date__c' };

    // DTO: Data transfer object
    public class RecordDTO {
        @AuraEnabled public Id recordId { get; set; }
        @AuraEnabled public String recordName { get; set; }
        @AuraEnabled public String recordType { get; set; }
        @AuraEnabled public Id parentId { get; set; }
        @AuraEnabled public String parentName { get; set; }
        @AuraEnabled public String status { get; set; }
        @AuraEnabled public Date recordDate { get; set; }

        public RecordDTO(
            Id recordId,
            String recordName,
            String recordType,
            Id parentId,
            String parentName,
            String status,
            Date recordDate
        ) {
            this.recordId = recordId;
            this.recordName = recordName;
            this.recordType = recordType;
            this.parentId = parentId;
            this.parentName = parentName;
            this.status = status;
            this.recordDate = recordDate;
        }
    }
    // Pagination response
    public class PageResult {
        @AuraEnabled public List<RecordDTO> records { get; set; }
        @AuraEnabled public Boolean hasNextPage { get; set; }
        @AuraEnabled public String nextCursor { get; set; }

        public PageResult() {
            records = new List<RecordDTO>();
            hasNextPage = false;
        }
    }
    // Cursor information

    public class CursorData {
        public String sortBy;
        public String sortDirection;
        public String sortValue;
        public String lastId;
        public String recordType;
        public String statusFilter;
        public String projectId;
    }

    @AuraEnabled
    public static PageResult getRelatedRecords(
        Id projectId,
        String statusFilter,
        String sortBy,
        String sortDirection,
        String cursor,
        Integer pageSize
    ) {
        // Validate info
        if (projectId == null ||
            projectId.getSObjectType() != Object_A__c.SObjectType) {

            throw new AuraHandledException(
                'Invalid Object A ID.'
            );
        }

        if (String.isBlank(sortBy)) {
            sortBy = 'Date__c';
        }

        if (!ALLOWED_SORT_FIELDS.contains(sortBy)) {
            throw new AuraHandledException(
                'Invalid sort field.'
            );
        }

        if (String.isBlank(sortDirection)) {
            sortDirection = 'ASC';
        }

        sortDirection = sortDirection.toUpperCase();

        if (sortDirection != 'ASC' &&
            sortDirection != 'DESC') {

            throw new AuraHandledException(
                'Invalid sort direction.'
            );
        }

        if (pageSize == null || pageSize <= 0) {
            pageSize = DEFAULT_PAGE_SIZE;
        }

        pageSize = Math.min(pageSize, MAX_PAGE_SIZE);

        if (String.isBlank(statusFilter)) {
            statusFilter = 'All';
        }

        if (statusFilter.length() > 80) {
            throw new AuraHandledException(
                'Invalid status filter.'
            );
        }
        // Validate
        // Decode and validate cursor
        CursorData cursorData;

        if (!String.isBlank(cursor)) {

            try {

                String decoded = EncodingUtil.base64Decode(
                    cursor
                ).toString();

                cursorData = (CursorData) JSON.deserialize(
                    decoded,
                    CursorData.class
                );

                if (cursorData == null ||
                    cursorData.sortBy != sortBy ||
                    cursorData.sortDirection != sortDirection ||
                    cursorData.statusFilter != statusFilter ||
                    cursorData.projectId != String.valueOf(projectId)) {

                    throw new AuraHandledException(
                        'Invalid pagination cursor.'
                    );
                }

                Id lastId = Id.valueOf(cursorData.lastId);

                Boolean validType =
                    (cursorData.recordType == 'Object B' &&
                     lastId.getSObjectType() == Object_B__c.SObjectType)
                    ||
                    (cursorData.recordType == 'Object C' &&
                     lastId.getSObjectType() == Object_C__c.SObjectType);

                if (!validType) {
                    throw new AuraHandledException(
                        'Invalid cursor record type.'
                    );
                }

                if (sortBy == 'Date__c') {
                    Date.valueOf(cursorData.sortValue);
                } else if (cursorData.sortValue == null) {
                    throw new AuraHandledException(
                        'Invalid cursor value.'
                    );
                }

            } catch (Exception e) {

                throw new AuraHandledException(
                    'Invalid pagination cursor.'
                );
            }
        }

        // Query pageSize + 1 to detect next page
        Integer fetchLimit = pageSize + 1;

        // Get records independently
        List<Object_B__c> objectBRecords = queryObjectB(
            projectId,
            statusFilter,
            sortBy,
            sortDirection,
            cursorData,
            fetchLimit
        );

        List<Object_C__c> objectCRecords = queryObjectC(
            projectId,
            statusFilter,
            sortBy,
            sortDirection,
            cursorData,
            fetchLimit
        );

        // Normalize records
        List<RecordDTO> combined = new List<RecordDTO>();

        for (Object_B__c record : objectBRecords) {

            combined.add(new RecordDTO(
                record.Id,
                record.Name,
                'Object B',
                record.Object_A__c,
                record.Object_A__r.Name,
                record.Status__c,
                record.Date__c
            ));
        }

        for (Object_C__c record : objectCRecords) {

            combined.add(new RecordDTO(
                record.Id,
                record.Name,
                'Object C',
                record.Object_B__c,
                record.Object_B__r.Name,
                record.Status__c,
                record.Date__c
            ));
        }

        // Global sorting
        combined.sort(new RecordComparator(
            sortBy,
            sortDirection
        ));

        // Build response
        PageResult result = new PageResult();

        Integer resultSize = Math.min(
            combined.size(),
            pageSize
        );

        for (Integer i = 0; i < resultSize; i++) {
            result.records.add(combined[i]);
        }

        result.hasNextPage = combined.size() > pageSize;

        // Generate next cursor
        if (result.hasNextPage && !result.records.isEmpty()) {

            RecordDTO lastRecord =
                result.records[result.records.size() - 1];

            CursorData next = new CursorData();

            next.sortBy = sortBy;
            next.sortDirection = sortDirection;
            next.recordType = lastRecord.recordType;
            next.lastId = String.valueOf(lastRecord.recordId);
            next.statusFilter = statusFilter;
            next.projectId = String.valueOf(projectId);

            next.sortValue = sortBy == 'Name'
                ? lastRecord.recordName
                : String.valueOf(lastRecord.recordDate);

            result.nextCursor = EncodingUtil.base64Encode(
                Blob.valueOf(JSON.serialize(next))
            );
        }

        return result;
    }
    // Query Object B
    private static List<Object_B__c> queryObjectB(
        Id projectId,
        String statusFilter,
        String sortBy,
        String direction,
        CursorData cursorData,
        Integer fetchLimit
    ) {

        String whereClause = 'Object_A__c = :projectId';

        Map<String, Object> binds = new Map<String, Object>{
            'projectId' => projectId,
            'fetchLimit' => fetchLimit
        };

        if (statusFilter != 'All') {
            whereClause += ' AND Status__c = :statusFilter';
            binds.put('statusFilter', statusFilter);
        }

        if (sortBy == 'Date__c') {
            whereClause += ' AND Date__c != null';
        }

        String cursorCondition = buildCursorCondition(
            sortBy,
            direction,
            cursorData,
            0,
            binds
        );

        if (cursorCondition != null) {
            whereClause += ' AND ' + cursorCondition;
        }

        String query =
            'SELECT Id, Name, Status__c, Date__c, ' +
            'Object_A__c, Object_A__r.Name ' +
            'FROM Object_B__c ' +
            'WHERE ' + whereClause +
            ' ORDER BY ' + sortBy + ' ' + direction +
            ', Id ' + direction +
            ' LIMIT :fetchLimit';

        return (List<Object_B__c>) Database.queryWithBinds(
            query,
            binds,
            AccessLevel.USER_MODE
        );
    }
    // Query Object C

    private static List<Object_C__c> queryObjectC(
        Id projectId,
        String statusFilter,
        String sortBy,
        String direction,
        CursorData cursorData,
        Integer fetchLimit
    ) {

        String whereClause =
            'Object_B__r.Object_A__c = :projectId';

        Map<String, Object> binds = new Map<String, Object>{
            'projectId' => projectId,
            'fetchLimit' => fetchLimit
        };

        if (statusFilter != 'All') {
            whereClause += ' AND Status__c = :statusFilter';
            binds.put('statusFilter', statusFilter);
        }

        if (sortBy == 'Date__c') {
            whereClause += ' AND Date__c != null';
        }

        String cursorCondition = buildCursorCondition(
            sortBy,
            direction,
            cursorData,
            1,
            binds
        );

        if (cursorCondition != null) {
            whereClause += ' AND ' + cursorCondition;
        }

        String query =
            'SELECT Id, Name, Status__c, Date__c, ' +
            'Object_B__c, Object_B__r.Name ' +
            'FROM Object_C__c ' +
            'WHERE ' + whereClause +
            ' ORDER BY ' + sortBy + ' ' + direction +
            ', Id ' + direction +
            ' LIMIT :fetchLimit';

        return (List<Object_C__c>) Database.queryWithBinds(
            query,
            binds,
            AccessLevel.USER_MODE
        );
    }
    // Build global cursor condition
    // Object B rank = 0
    // Object C rank = 1

    private static String buildCursorCondition(
    String sortBy,
    String direction,
    CursorData cursorData,
    Integer currentRank,
    Map<String, Object> binds
) {
    if (cursorData == null) {
        return null;
    }

    Integer cursorRank =
        cursorData.recordType == 'Object B' ? 0 : 1;

    String comparison = direction == 'ASC' ? '>' : '<';
    String field = sortBy;

    binds.put(
        'lastSortValue',
        sortBy == 'Date__c'
            ? (Object) Date.valueOf(cursorData.sortValue)
            : (Object) cursorData.sortValue
    );

    binds.put('lastId', Id.valueOf(cursorData.lastId));

    // Mesmo tipo: desempata pelo ID.
    if (currentRank == cursorRank) {
        return '(' +
            field + ' ' + comparison + ' :lastSortValue' +
            ' OR (' + field + ' = :lastSortValue' +
            ' AND Id ' + comparison + ' :lastId))';
    }

    // A ordem dos tipos também se inverte em DESC.
    Boolean currentTypeComesAfterCursor =
        direction == 'ASC'
            ? currentRank > cursorRank
            : currentRank < cursorRank;

    if (currentTypeComesAfterCursor) {
        // Inclui os valores iguais, porque este tipo vem depois.
        return field + ' ' + comparison + '= :lastSortValue';
    }

    // Exclui os valores iguais, porque este tipo vem antes.
    return field + ' ' + comparison + ' :lastSortValue';
}

    // comparator

    public class RecordComparator implements Comparator<RecordDTO> {

    private String sortBy;
    private String direction;

    public RecordComparator(String sortBy, String direction) {
        this.sortBy = sortBy;
        this.direction = direction;
    }

    public Integer compare(RecordDTO a, RecordDTO b) {
        Integer result = 0;
        system.debug('RecordDTO'+ a.recordName);
        
        if (sortBy == 'Name') {
            String nameA = a.recordName == null
                ? ''
                : a.recordName.toLowerCase();

            String nameB = b.recordName == null
                ? ''
                : b.recordName.toLowerCase();

            if (nameA < nameB) {
                result = -1;
            } else if (nameA > nameB) {
                result = 1;
            }

        } else {
            Date dateA = a.recordDate;
            Date dateB = b.recordDate;
            system.debug('dateA'+ dateA);
            if (dateA == null && dateB != null) {
                result = -1;
            } else if (dateA != null && dateB == null) {
                result = 1;
            } else if (dateA != null && dateB != null) {
                if (dateA < dateB) {
                    result = -1;
                } else if (dateA > dateB) {
                    result = 1;
                }
            }
        }

        // Em caso de empate, Object B aparece antes de Object C.
        if (result == 0) {
            Integer rankA = a.recordType == 'Object B' ? 0 : 1;
            Integer rankB = b.recordType == 'Object B' ? 0 : 1;

            if (rankA < rankB) {
                result = -1;
            } else if (rankA > rankB) {
                result = 1;
            }
        }

        // Desempate final pelo ID.
        if (result == 0) {
            String idA = String.valueOf(a.recordId);
            String idB = String.valueOf(b.recordId);

            if (idA < idB) {
                result = -1;
            } else if (idA > idB) {
                result = 1;
            }
        }

        // Inverter a ordenação quando for DESC.
        return direction == 'DESC' ? -result : result;
    }
}
}