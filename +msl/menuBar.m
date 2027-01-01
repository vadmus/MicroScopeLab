function [menus,buttons] = menuBar(fig,root)
% Width in pixels. Edit the padding, save this file and reopen the viewer.
sidePaddingPx = 15;
baseWidths = [42 60 92 56];  % File, Layers, Processing, About
widths = baseWidths+2*sidePaddingPx;
labels = {'File','Layers','Processing','About'};
tags = {'fileMenu','layersMenu','processingMenu','aboutMenu'};
gap = 2;
bar = uigridlayout(root,[1 5],'ColumnWidth',[num2cell(widths) {'1x'}], ...
    'ColumnSpacing',gap,'RowHeight',{'1x'},'Padding',[0 0 0 0], ...
    'BackgroundColor',[.94 .96 .97],'Tag','menuBar');
menus = gobjects(1,4); buttons = gobjects(1,4);
for j=1:4
    menus(j) = uicontextmenu(fig,'Tag',[tags{j} 'Popup']);
    % A text-only push button centers its caption by default.
    left = 1+sum(widths(1:j-1))+(j-1)*gap;
    buttons(j) = uibutton(bar,'Text',labels{j},'FontSize',13, ...
        'FontColor',[.065 .125 .18],'BackgroundColor',[.98 .99 1], ...
        'Tag',tags{j}, ...
        'ButtonPushedFcn',@(~,~) open(menus(j),round(left), ...
            max(1,round(fig.Position(4)-root.RowHeight{1}))));
end
end
